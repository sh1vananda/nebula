#pragma once
#include <stdint.h>
#include <math.h>

// Shared by the CPU tile renderer and CUDA. Coordinates use the short side
// of the frame as a unit, so structures keep their proportions in portrait.
#ifdef __CUDACC__
#define FIELD static __device__ inline
#else
#define FIELD static inline
#endif

typedef struct { float r, g, b; } Radiance;
typedef struct { float x, y; } Point2;
typedef struct { float edge, center, id; } Cell;

FIELD Radiance light(float r, float g, float b) {
    Radiance c = {r,g,b};
    return c;
}

FIELD Radiance illuminate(Radiance base, Radiance tint, float amount) {
    return light(base.r + tint.r*amount, base.g + tint.g*amount, base.b + tint.b*amount);
}

FIELD uint32_t scramble(uint32_t x) {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    return x ^ (x >> 16);
}

FIELD float unitRandom(uint32_t x) {
    return (scramble(x) >> 8) * (1.f/16777216.f);
}

FIELD uint32_t latticeKey(int x, int y, uint32_t seed) {
    return seed + (uint32_t)x * 0x9e3779b9u + (uint32_t)y * 0x85ebca6bu;
}

FIELD float mixField(float a, float b, float t) { return a + (b-a)*t; }
FIELD float smoothField(float t) { return t*t*(3.f-2.f*t); }
FIELD float falloff(float x) { return expf(-fabsf(x)); }
FIELD float bell(float x) { return expf(-x*x); }
FIELD float radius2(float x, float y) { return sqrtf(x*x+y*y); }

FIELD float noiseField(float x, float y, uint32_t seed) {
    int i = (int)floorf(x), j = (int)floorf(y);
    float u = smoothField(x-i), v = smoothField(y-j);
    float a = mixField(unitRandom(latticeKey(i,j,seed)), unitRandom(latticeKey(i+1,j,seed)), u);
    float b = mixField(unitRandom(latticeKey(i,j+1,seed)), unitRandom(latticeKey(i+1,j+1,seed)), u);
    return mixField(a,b,v)*2.f-1.f;
}

FIELD float turbulence2(float x, float y, uint32_t seed, int octaves) {
    float sum = 0.f, amplitude = .56f;
    for (int i=0; i<octaves; ++i) {
        sum += noiseField(x,y,seed+i)*amplitude;
        float next = 1.62f*x - 1.23f*y + 9.3f;
        y = 1.23f*x + 1.62f*y - 4.7f;
        x = next;
        amplitude *= .52f;
    }
    return sum;
}

FIELD Cell nearestCells(float x, float y, uint32_t key) {
    int ix = (int)floorf(x), iy = (int)floorf(y);
    float first = 10.f, second = 10.f, id = 0.f;
    for (int j=iy-1; j<=iy+1; ++j) {
        for (int i=ix-1; i<=ix+1; ++i) {
            uint32_t k = latticeKey(i,j,key);
            float dx = x-i-.12f-.76f*unitRandom(k);
            float dy = y-j-.12f-.76f*unitRandom(k+1);
            float d = dx*dx+dy*dy;
            if (d < first) {
                second = first;
                first = d;
                id = unitRandom(k+2);
            } else second = fminf(second,d);
        }
    }
    Cell cell = {sqrtf(second)-sqrtf(first),sqrtf(first),id};
    return cell;
}

FIELD float stardust(float x, float y, float frequency, uint32_t seed) {
    x *= frequency;
    y *= frequency;
    int ix = (int)floorf(x), iy = (int)floorf(y);
    uint32_t k = latticeKey(ix,iy,seed);
    float chance = unitRandom(k);
    if (chance < .77f) return 0.f;
    float dx = x-ix-.15f-.7f*unitRandom(k+1);
    float dy = y-iy-.15f-.7f*unitRandom(k+2);
    float d = (dx*dx+dy*dy)*1300.f;
    return (expf(-d)+.055f*expf(-.06f*d))*powf(chance,25.f);
}

// Follow the nearest daughter at each fork of a seeded branching network.
FIELD float branches(float x, float y, uint32_t key) {
    float trunk = 0.f, spread = .39f+.34f*unitRandom(key+87), start = -.97f, length = .48f;
    float filament = 0.f;
    for (int i=0; i<9; ++i) {
        float t = fminf(1.f, fmaxf(0.f,(y-start)/length));
        float side = x < trunk ? -1.f : 1.f;
        key = scramble(key + (side < 0 ? 17u : 49u));
        float target = trunk + side*spread*(.68f+.5f*unitRandom(key));
        float dx = x-mixField(trunk,target,smoothField(t));
        float dy = y-(start+t*length);
        float d = radius2(dx,dy);
        float width = .0012f+.009f*spread;
        filament += (falloff(d/width)+.2f*falloff(d/(width*6.f)))/(1.f+.23f*i);
        trunk = target;
        start += length;
        length *= .68f+.18f*unitRandom(key+4);
        spread *= .42f+.16f*unitRandom(key+5);
    }
    return filament;
}

FIELD Radiance eventSample(float x, float y, uint32_t key, int event) {
    float angle = (unitRandom(key+1)-.5f)*(event == 0 ? 1.2f : 2.7f);
    float zoom = .84f+.47f*unitRandom(key+2);
    x = x*zoom + (unitRandom(key+3)-.5f)*.72f;
    y = y*zoom + (unitRandom(key+4)-.5f)*.48f;
    float a = x*cosf(angle)-y*sinf(angle);
    float b = x*sinf(angle)+y*cosf(angle);
    float flow = .33f+.49f*unitRandom(key+5);
    float u = a + flow*turbulence2(a*1.5f,b*1.5f,key+13,5);
    float v = b + flow*turbulence2(a*1.5f,b*1.5f,key+27,5);
    float cloud = turbulence2(u*3.f,v*3.f,key+71,7);
    float detail = turbulence2(13.f*u,13.f*v,key+97,6);
    float mist = .5f+.5f*cloud;
    float phase = 6.2831853f*unitRandom(key+7);
    float dust = stardust(x,y,36.f,key+21) + .44f*stardust(x,y,91.f,key+31);
    Radiance c = light(.0012f,.0016f,.004f);
    float intensity = .69f+.55f*unitRandom(key+8);
    float drift = unitRandom(key+10);
    float asymmetry = unitRandom(key+11)-.5f;

    switch (event) {
    case 0: { // Life: a branching colony carried by a current.
        float growth = branches(u*.84f,v,key);
        if (drift > .5f)
            growth += .55f*branches(.78f*v-.52f*u+.27f,.78f*u+.52f*v+.19f,key+307);
        float veil = bell((u+.27f*sinf(v*4.f+phase))*.95f)*bell(v*.9f);
        float spores = stardust(u,v,17.f,key+41);
        c = illuminate(c,light(.018f,.38f,.32f),veil*mist*mist*(.42f+detail*.35f));
        c = illuminate(c,light(.15f,.93f,.62f),growth*(.33f+mist));
        c = illuminate(c,light(1.f,.58f,.14f),veil*(spores+growth*growth*.52f+dust*.26f));
        break;
    }
    case 1: { // Universe: differential rotation shears a turbulent disk.
        float tilt = 1.3f+1.7f*unitRandom(key+9);
        float r = radius2(a,b*tilt);
        float twist = (2.f+unitRandom(key+6)*3.f)/(r+.43f);
        float sx = a*cosf(twist)-b*tilt*sinf(twist);
        float sy = a*sinf(twist)+b*tilt*cosf(twist);
        float gas = turbulence2(sx*3.f,sy*3.f,key+39,8);
        float arms = 1.f+floorf(drift*4.f);
        float arm = sinf(arms*(atan2f(sy,sx)+phase)+gas*3.f);
        float density = expf(2.6f*gas+.88f*arm-1.8f*r);
        float obscuration = expf(-3.f*fmaxf(0.f,cloud+.18f*detail));
        c = illuminate(c,light(.19f,.33f,.92f),density*.45f*obscuration);
        c = illuminate(c,light(.95f,.21f,.11f),density*mist*.58f);
        c = illuminate(c,light(1.f,.65f,.35f),falloff(5.f*r)*3.f*obscuration);
        c = illuminate(c,light(.75f,.86f,1.f),dust*(1.f+2.f*density));
        break;
    }
    case 2: { // Death: expanding shock fronts fragment into cooling ejecta.
        float r = radius2(a,b*(.86f+.8f*drift));
        float lobes = 2.f+floorf(unitRandom(key+90)*5.f);
        float shock = r-(.64f+.29f*asymmetry)-(.19f+.25f*drift)*cloud-.058f*detail
                    -(.095f+.13f*asymmetry)*sinf(atan2f(b,a)*lobes+phase);
        float ash = falloff(shock*4.f)*mist*mist;
        float rim = falloff(shock*55.f)+.33f*falloff((shock+.075f)*75.f);
        c = illuminate(c,light(.14f,.48f,.7f),ash*1.5f+rim*.47f);
        c = illuminate(c,light(1.f,.26f,.055f),rim*(.6f+detail)*1.3f+ash*cloud*cloud);
        c = illuminate(c,light(.8f,.84f,1.f),dust*(.27f+ash*2.f)+falloff(r*95.f)*3.f);
        break;
    }
    case 3: { // Pain: a propagating tensile crack and secondary fractures.
        float crack = a+(.25f+.41f*drift)*turbulence2(.4f,b*2.1f,key+47,9)+.065f*detail;
        float fork = fmaxf(0.f,b+asymmetry);
        crack = fabsf(crack)-fork*fork*(.09f+.38f*drift);
        float stress = falloff(3.7f*crack)*(.7f+.55f*cloud);
        Cell splits = nearestCells(3.f*u,4.f*v,key+421);
        float tears = falloff(splits.edge*60.f)*stress;
        c = illuminate(c,light(.77f,.012f,.026f),stress*stress*1.45f+tears);
        c = illuminate(c,light(1.f,.25f,.043f),falloff(crack*39.f)*(.8f+detail)+.38f*tears);
        c = illuminate(c,light(1.f,.65f,.42f),falloff(crack*230.f)*2.f+dust*stress);
        break;
    }
    case 4: { // Suffering: filaments stretched around a constriction.
        float neck = .065f+.12f*drift+.81f*(1.f-bell((a-asymmetry)*(.95f+drift)));
        if (drift > .62f) neck *= 1.f-.68f*bell((a+1.1f)*2.8f);
        float strain = (b+(.17f+.28f*drift)*sinf(a*2.f+phase)+.13f*cloud)/neck;
        float fibers = turbulence2(u*.78f,strain*17.f,key+111,6);
        float envelope = bell(strain*.74f)*(.56f+.45f*detail);
        float threads = falloff(19.f*fibers)*envelope;
        c = illuminate(c,light(.33f,.11f,.43f),envelope*.47f+threads);
        c = illuminate(c,light(.9f,.28f,.13f),threads*(1.f-neck)*1.8f+envelope*dust);
        c = illuminate(c,light(.32f,.51f,.91f),envelope*fibers*fibers);
        break;
    }
    case 5: { // Biology: displaced cellular domains and translucent membranes.
        float scale = 1.35f+3.2f*unitRandom(key+6);
        Cell cell = nearestCells(scale*u,scale*(v+.35f*cloud)*(.63f+drift),key+305);
        float wall = falloff(32.f*cell.edge)+.14f*falloff(5.f*cell.edge);
        float nucleus = bell((cell.center-.13f-.04f*detail)*33.f);
        float body = falloff(2.f*cell.center)*(.5f+detail*.42f);
        float focus = .13f+bell(.9f*a+cloud)*bell(.92f*b);
        c = illuminate(c,light(.016f,.48f,.69f),focus*(wall*.85f+body));
        c = illuminate(c,light(.83f,.15f,.39f),focus*cell.id*(body+.6f*nucleus));
        c = illuminate(c,light(.38f,1.f,.76f),focus*(dust*.35f+wall*wall*.45f));
        break;
    }
    default: { // Chemistry: colliding spiral wavefronts with phase defects.
        float distance = 10.f, winding = phase;
        int sources = 1+(int)(4.f*drift);
        for (int i=0; i<sources; ++i) {
            float dx = u-(unitRandom(key+230+i)*2.f-1.f);
            float dy = v-(unitRandom(key+260+i)*1.4f-.7f);
            distance = fminf(distance,radius2(dx,dy));
            winding += (i%2 ? -1.f : 1.f)*atan2f(dy,dx);
        }
        float speed = 18.f+14.f*unitRandom(key+22);
        float wave = speed*distance+winding;
        float crest = .5f+.5f*cosf(wave);
        float film = .12f+.85f*bell(.8f*a+.6f*b+cloud);
        c = illuminate(c,light(.11f,.18f,.84f),film*mist*(1.f-crest));
        c = illuminate(c,light(.95f,.31f,.04f),film*powf(crest,9.f)*(.7f+.45f*detail));
        c = illuminate(c,light(.13f,.92f,.83f),film*powf(.5f+.5f*sinf(wave),6.f)*mist);
        break;
    }
    }
    // Vary the spectrum with the seed while retaining each process's color family.
    float tint = unitRandom(key+117)-.5f;
    float fade = intensity/(1.f+.26f*(x*x+y*y));
    return light(c.r*fade*expf(tint*1.45f),c.g*fade*expf(asymmetry),c.b*fade*expf(-tint*1.45f));
}

#include "evolution.h"
#include "deep.h"

FIELD Radiance eventPixel(int x, int y, int w, int h, int samples, uint64_t seed, int event) {
    uint32_t key = scramble((uint32_t)seed) ^ scramble((uint32_t)(seed >> 32)+941u);
    uint32_t history = scramble((uint32_t)(seed >> 32) ^ scramble(key+57u));
    uint32_t pixel = latticeKey(x,y,key);
    float scale = 2.f/(float)(w<h?w:h);
    Radiance total = light(0,0,0);
    for (int s=0; s<samples; ++s) {
        float u = (x+unitRandom(pixel+2u*s)-.5f*w)*scale;
        float v = (.5f*h-y-unitRandom(pixel+2u*s+1u))*scale;
        Radiance sample = event == 7 ? evolve(u,v,key,history) : eventSample(u,v,key,event);
        total = illuminate(total,sample,1.f);
    }
    return light(total.r/samples,total.g/samples,total.b/samples);
}
#undef FIELD
