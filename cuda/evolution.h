#pragma once

// Each seed builds a vector field from interacting, moving sources.
// Evaluate it along a tracer, retaining its chemical and strain history.
typedef struct {
    float x, y, frequency, strength, phase;
    int law;
} Source;

FIELD Source makeSource(uint32_t key, int index) {
    uint32_t k = scramble(key + 197u*index);
    Source s;
    s.x = (unitRandom(k+1)-.5f)*2.3f;
    s.y = (unitRandom(k+2)-.5f)*1.48f;
    s.frequency = 1.25f+4.5f*unitRandom(k+3);
    s.strength = (.34f+.66f*unitRandom(k+4))*(unitRandom(k+5)<.5f ? -1.f : 1.f);
    s.phase = 6.2831853f*unitRandom(k+6);
    s.law = (int)(scramble(key+37u)%6u);
    if (index) s.law = (s.law+1+index+(int)(scramble(k+7)%4u))%6;
    return s;
}

FIELD Point2 influence(Source s, Point2 p, float time, float reagent) {
    float phase = s.phase+time*.63f;
    float x = p.x-s.x-.14f*sinf(phase);
    float y = p.y-s.y-.14f*cosf(phase*.81f);
    float r2 = x*x+y*y;
    float f = s.frequency;
    float weight = s.strength/(1.f+.52f*r2);
    Point2 velocity;
    switch (s.law) {
    case 0: { // Rotation accelerating toward the core
        float spin = 1.7f/(.13f+r2);
        velocity.x = -y*spin-.19f*x;
        velocity.y = x*spin-.19f*y;
        break;
    }
    case 1: // Intersecting standing waves
        velocity.x = sinf(f*y+phase)*cosf(f*.61f*x);
        velocity.y = cosf(f*x-phase)*sinf(f*.73f*y);
        break;
    case 2: { // Expanding and contracting fronts
        float r = sqrtf(.01f+r2);
        float impulse = sinf(f*r-phase*2.f+reagent*2.f)/r;
        velocity.x = x*impulse;
        velocity.y = y*impulse;
        break;
    }
    case 3: // An unstable saddle sheared by chemistry
        velocity.x = .82f*x+sinf(y*f+phase)*.42f;
        velocity.y = -.82f*y+reagent*cosf(x*f-phase);
        break;
    case 4: { // Curl of a stream function
        float a = x*f+phase, b = y*f-reagent*2.f;
        velocity.x = sinf(a)*cosf(b);
        velocity.y = -cosf(a)*sinf(b);
        break;
    }
    default: // Fold the flow along a moving fault
        velocity.x = sinf(f*fabsf(y+.23f*x)+phase);
        velocity.y = cosf(f*fabsf(x-.43f*y)-phase);
        break;
    }
    velocity.x *= weight;
    velocity.y *= weight;
    return velocity;
}

FIELD Radiance spectrum(float hue) {
    float r = .5f+.5f*cosf(hue);
    float g = .5f+.5f*cosf(hue-2.094395f);
    float b = .5f+.5f*cosf(hue+2.094395f);
    return light(.045f+r*r,.045f+g*g,.045f+b*b);
}

FIELD Radiance evolve(float x, float y, uint32_t key, uint32_t history) {
    int count = 2+(int)(scramble(history+55)%3u);
    Source sources[4];
    for (int i=0; i<count; ++i) sources[i] = makeSource(history,i);
    int age = 18+(int)(scramble(key+57)%28u);
    float step = (.115f+.11f*unitRandom(key+63))/sqrtf((float)count);
    float zoom = .66f+.77f*unitRandom(history+12);
    float drift = .035f+.18f*unitRandom(history+25);
    Point2 p = {x*zoom,y*zoom};
    p.x += drift*turbulence2(x*2.f,y*2.f,key,5);
    p.y += drift*turbulence2(x*2.f,y*2.f,key+15,5);

    // Activator consumes a replenishing resource. The changing concentration
    // feeds back into propagation and the coupling between successive laws.
    float reagent = .42f+.37f*turbulence2(p.x*2.f,p.y*2.f,key+70,5);
    float fuel = .86f;
    float feed = .035f+.17f*unitRandom(key+32);
    float loss = .15f+.34f*unitRandom(key+31);
    float coupling = .17f+.63f*unitRandom(history+14);
    float glow = 0.f, strain = 0.f, closest = 8.f;
    float emission = 0.f, absorbed = 0.f;
    float angle = unitRandom(history+81)*6.2831853f;
    float nx = cosf(angle), ny = sinf(angle);
    float frequency = 2.4f+5.f*unitRandom(key+10);
    float phase = unitRandom(key+11)*6.2831853f;
    float previous = 0.f;
    for (int t=0; t<age; ++t) {
        float time = t*step;
        Point2 velocity = {0.f,0.f};
        for (int i=0; i<count; ++i) {
            Point2 q = {p.x+coupling*velocity.y,p.y-coupling*velocity.x};
            Point2 force = influence(sources[i],q,time,reagent);
            velocity.x += force.x;
            velocity.y += force.y;
        }
        float speed = radius2(velocity.x,velocity.y);
        float reaction = fuel*reagent*reagent;
        fuel += step*(feed*(1.f-fuel)-reaction);
        reagent += step*(reaction-loss*reagent+.11f*speed);
        float dt = step*(.67f+reagent)/(1.f+.31f*speed);
        p.x += dt*velocity.x;
        p.y += dt*velocity.y;
        float across = nx*p.x+ny*p.y;
        float along = ny*p.x-nx*p.y;
        float front = across+.32f*sinf(frequency*along+phase+reagent*3.f)+.22f*cosf(time);
        closest = fminf(closest,fabsf(front));
        glow += falloff(front*7.f)*(.3f+reagent);
        float opacity = 1.f-expf(-dt*(.1f+speed)*fuel);
        emission += (1.f-absorbed)*opacity*reagent*bell(front*2.5f);
        absorbed += (1.f-absorbed)*opacity;
        strain += fabsf(speed-previous);
        previous = speed;
    }

    // Fine wisps follow the deformed coordinates. Slow material absorbs light.
    float veil = turbulence2(p.x*2.2f,p.y*2.2f,key+91,7);
    float grain = turbulence2(p.x*8.f,p.y*8.f,key+92,5);
    float ridge = fabsf(veil+.25f*grain+.42f*(reagent-.46f));
    float fog = expf(-.58f*(p.x*p.x+p.y*p.y));
    float envelope = .14f+.86f*bell(.51f*x+.18f*y)*bell(.65f*y);
    float energy = (.16f+1.6f*reagent*reagent)*(.35f+.65f*fog);
    float filament = falloff(32.f*ridge)+.23f*falloff(8.f*ridge);
    float wake = glow/age;
    float hue = unitRandom(history+120)*6.2831853f;
    Radiance cold = spectrum(hue);
    Radiance warm = spectrum(hue+1.05f+2.7f*unitRandom(key+129));
    Radiance core = illuminate(light(.68f,.67f,.65f),warm,.55f);
    Radiance c = light(.0015f,.001f,.003f);
    float density = energy*envelope;
    // Vary what survives in the exposure: advected membranes, diffuse
    // emission through absorbing material, or traces of the sharpest folds.
    float medium = unitRandom(history+173);
    if (medium < .32f) {
        float size = 1.6f+unitRandom(key+176)*3.f;
        Cell cell = nearestCells(size*p.x,size*p.y,history+177);
        float shell = falloff(cell.edge*(12.f+18.f*fuel));
        float body = bell(cell.center*(1.5f+reagent));
        float scatter = envelope*(.08f+emission+fog*.32f);
        c = illuminate(c,cold,scatter*(body+shell*.7f)*(.55f+.4f*veil));
        c = illuminate(c,warm,scatter*(shell+.4f*body)*cell.id);
        c = illuminate(c,core,scatter*shell*shell*(.25f+strain*.22f));
    } else if (medium < .63f) {
        float lightPath = envelope*emission*(.48f+absorbed);
        float vapor = expf(2.75f*veil+.73f*grain);
        c = illuminate(c,cold,density*vapor*(.23f+.22f*strain));
        c = illuminate(c,warm,lightPath*(.64f+.77f*vapor));
        c = illuminate(c,core,lightPath*lightPath*vapor*1.65f);
    } else {
        c = illuminate(c,cold,density*fmaxf(0.f,.11f+.9f*filament+.2f*veil)*(.45f+strain*.28f));
        c = illuminate(c,warm,density*(wake*1.65f+falloff(closest*47.f)*.24f));
        c = illuminate(c,core,density*(filament*filament*(wake*3.f+.17f)+wake*wake*1.7f));
    }
    c = illuminate(c,core,stardust(x,y,53.f,key+83)*(.025f+.45f*wake));
    return c;
}
