#pragma once

// Each seed writes a short program for the whole volume. Its instructions
// are shared across neighboring rays. Only subpixel and depth jitter vary.
typedef struct {
    uint32_t opcode;
    float phase, gain, skew;
} Mutation;

FIELD Mutation mutation(uint32_t key, int index) {
    uint32_t k = scramble(key + 0x9e3779b9u * (uint32_t)index);
    Mutation m = {k % 10u, 6.2831853f*unitRandom(k+1),
                  .38f+1.03f*unitRandom(k+2), 2.f*unitRandom(k+3)-1.f};
    return m;
}

FIELD VolumePoint mutatePoint(VolumePoint p, Mutation m, float memory) {
    float x = p.x, y = p.y, z = p.z;
    float a = m.phase+memory*m.skew;
    float g = m.gain;
    switch (m.opcode) {
    case 0: // Vortex with a soft singularity
        a += 2.f*g/(.17f+x*x+y*y+.21f*z*z);
        p.x = x*cosf(a)-y*sinf(a);
        p.y = x*sinf(a)+y*cosf(a);
        break;
    case 1: // Offset reflection
        p.x = fabsf(x+g*.5f)-g;
        p.y = y+.38f*sinf(a+z*3.f);
        p.z = fabsf(z-m.skew)-.61f;
        break;
    case 2: // Coupled shear waves
        p = foldVolume(p,a,g*.71f);
        break;
    case 3: { // Inversion blended into the original flow
        float inv = (1.2f+g)/(.43f+x*x+y*y+z*z);
        p.x = x*inv+.31f*cosf(a);
        p.y = y*inv-.31f*sinf(a);
        p.z = z*inv+.24f*memory;
        break;
    }
    case 4: // Complex squaring on a bounded plane
        g = (g+.82f)/(1.f+x*x+y*y);
        p.x = (x*x-y*y)*g+.46f*cosf(a);
        p.y = 2.f*x*y*g+.46f*sinf(a);
        p.z = z+.35f*sinf(x*y+a);
        break;
    case 5: // Helical winding
        a += z*g*2.6f;
        p.x = x*cosf(a)+y*sinf(a);
        p.y = y*cosf(a)-x*sinf(a);
        p.z = z+.26f*cosf(x*3.f+a);
        break;
    case 6: // Cross-coupled oscillators
        p.x = sinf(y*g*2.f+a)+.42f*x;
        p.y = cosf(z*g*2.f-a)+.42f*y;
        p.z = sinf(x*g*2.f+a)+.42f*z;
        break;
    case 7: // A radial wave pushes against a moving fault
        p.z = z+g*sinf(4.f*radius2(x,y)+a);
        p.x = x+.42f*fabsf(y+m.skew*z);
        break;
    case 8: // Stretch across the principal axes
        p.x = x*(1.f+.6f*g)+.3f*sinf(a+y);
        p.y = y/(1.f+.6f*g)+.28f*cosf(a+z);
        p.z = z+.28f*sinf(x*3.f+y);
        break;
    default: // Curl of a periodic field
        p.x = x+.56f*g*(cosf(y+a)-sinf(z*2.f));
        p.y = y+.56f*g*(cosf(z-a)-sinf(x*2.f));
        p.z = z+.56f*g*(cosf(x+a)-sinf(y*2.f));
        break;
    }
    // Permute the axes and softly bound the iterate before the next law.
    float limit = 1.19f/sqrtf(1.f+.11f*(p.x*p.x+p.y*p.y+p.z*p.z));
    VolumePoint next = {p.z*limit,p.x*limit,p.y*limit};
    return next;
}

FIELD Radiance devilSample(float x, float y, float jitter, uint32_t key, uint32_t history) {
    const int slices = 144;
    const float dz = 4.f/slices;
    int length = 9+(int)(scramble(history+12)%9u);
    float zoom = .58f+unitRandom(key+91)*1.08f;
    float angle = unitRandom(history+191)*6.2831853f;
    float u = zoom*(x*cosf(angle)-y*sinf(angle))+.72f*(unitRandom(key+35)-.5f);
    float v = zoom*(x*sinf(angle)+y*cosf(angle))+.72f*(unitRandom(key+61)-.5f);
    float hue = unitRandom(history+120)*6.2831853f;
    Radiance ash = spectrum(hue);
    Radiance fire = spectrum(hue+1.4f+3.48f*unitRandom(key+23));
    Radiance flash = illuminate(light(.56f,.51f,.49f),spectrum(6.2831853f*unitRandom(key+71)),.67f);
    float pitch = 1.3f+unitRandom(history+72)*4.f;
    float slant = unitRandom(key+54)-.5f;
    float energy = .36f+unitRandom(history+77)*.56f;
    float transmission = 1.f;
    Radiance sum = light(.0007f,.00035f,.0013f);

    for (int i=0; i<slices; ++i) {
        float z = (i+jitter)*dz-2.f;
        VolumePoint initial = {u*(1.f+.18f*z)+slant*z,v*(1.f+.18f*z),z};
        VolumePoint p = initial;
        float memory = .42f*sinf(pitch*u+v-z);
        float ridge = 0.f, twist = 0.f, track = 0.f;
        float amplitude = .52f;
        for (int j=0; j<length; ++j) {
            Mutation m = mutation(history,j);
            VolumePoint next = mutatePoint(p,m,memory);
            float flux = sinf(next.x*next.z+next.y*m.gain+m.phase);
            memory = .63f*memory+.37f*flux;
            // Reinjection keeps the late folds tied to the original ray.
            p.x = next.x+.19f*initial.x;
            p.y = next.y+.19f*initial.y;
            p.z = next.z+.19f*initial.z;
            ridge += amplitude*(p.y+.53f*flux);
            twist += amplitude*(p.x-.52f*p.z);
            track += falloff(11.f*(p.z+memory))*amplitude;
            amplitude *= energy;
        }
        float envelope = bell(.79f*z)*bell(.53f*x)*bell(.65f*y);
        float front = ridge+.21f*memory+.28f*twist;
        float sheet = falloff(31.f*front);
        float vapor = falloff(3.8f*front);
        float strands = falloff(24.f*(twist+.32f*sinf(pitch*ridge+memory)));
        float spark = bell(9.f*memory)*strands;
        float mass = envelope*(4.8f*sheet+.37f*vapor+1.45f*strands+.85f*track);
        float weight = transmission*(1.f-expf(-dz*mass*2.8f));
        float heat = .5f+.5f*sinf(twist*pitch+memory+angle);
        sum = illuminate(sum,ash,weight*(.07f+track+.85f*sheet)*(1.1f-heat));
        sum = illuminate(sum,fire,weight*(.1f+1.75f*strands+sheet)*heat*heat);
        sum = illuminate(sum,flash,weight*(3.4f*spark+sheet*track*2.4f));
        transmission *= expf(-dz*mass*(2.8f+1.9f*heat));
        if (transmission < .002f) break;
    }
    return sum;
}
