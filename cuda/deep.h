#pragma once

// March a translucent volume. Each turbulent fold feeds the next octave,
// so its fine creases follow the large-scale motion of the material.
typedef struct { float x, y, z; } VolumePoint;

FIELD VolumePoint foldVolume(VolumePoint p, float phase, float bend) {
    float a = sinf(p.y+phase)+.55f*cosf(p.z-phase);
    float b = sinf(p.z+phase)+.55f*cosf(p.x-phase);
    float c = sinf(p.x+phase)+.55f*cosf(p.y-phase);
    VolumePoint q = {p.x+bend*a, p.y+bend*b, p.z+bend*c};
    return q;
}

FIELD Radiance deepSample(float x, float y, float jitter, uint32_t key, uint32_t history) {
    const int slices = 96;
    const float spacing = 3.6f/slices;
    float hue = 6.2831853f*unitRandom(history+120);
    Radiance cold = spectrum(hue);
    Radiance warm = spectrum(hue+1.05f+2.7f*unitRandom(key+129));
    Radiance plasma = illuminate(light(.58f,.51f,.45f),warm,.7f);
    float phase = unitRandom(key+203)*6.2831853f;
    float spin = (unitRandom(history+201)-.5f)*5.f;
    float angle = (unitRandom(history+15)-.5f)*2.8f;
    float width = .28f+.53f*unitRandom(key+193);
    float bend = .34f+.44f*unitRandom(history+91);
    float scale = 1.2f+1.58f*unitRandom(key+211);
    float offset = .8f*(unitRandom(key+207)-.5f);
    float tilt = unitRandom(history+3)-.5f;
    float u = x*cosf(angle)-y*sinf(angle)+offset;
    float v = y*cosf(angle)+x*sinf(angle);
    float transmission = 1.f;
    Radiance result = light(.0006f,.001f,.0023f);
    for (int i=0; i<slices; ++i) {
        float z = (i+jitter)*spacing-1.8f;
        float a = u*(1.f+.17f*z)+tilt*z;
        float b = v*(1.f+.17f*z);
        float twist = spin/(.85f+a*a+b*b+.55f*z*z);
        float dx = a*cosf(twist)-b*sinf(twist);
        float dy = a*sinf(twist)+b*cosf(twist);
        float axis = dy+.31f*sinf(2.3f*dx+phase+z);
        float mass = bell(axis/width)*bell(.86f*z)*bell(.65f*dx);
        if (mass < .001f) continue;

        VolumePoint p = {scale*dx,scale*dy,scale*z};
        p = foldVolume(p,phase,bend);
        p = foldVolume(p,phase+1.7f,bend*.68f);
        float layer = p.y+.36f*p.z+.46f*sinf(p.x+phase);
        float temperature = .5f+.5f*sinf(p.z+phase+p.x*1.2f);
        float amplitude = .39f;
        float texture = 0.f;
        for (int octave=0; octave<7; ++octave) {
            p = foldVolume(p,phase+.73f*octave,.49f);
            texture += amplitude*sinf(p.x+.74f*p.y)*cosf(p.z-.37f*p.x);
            float next = 1.45f*p.x-1.16f*p.z;
            p.z = 1.16f*p.x+1.45f*p.z;
            p.x = 1.86f*p.y;
            p.y = next;
            amplitude *= .54f;
        }
        float front = layer+texture;
        float skin = falloff(23.f*front);
        float mist = falloff(3.6f*front);
        float veins = falloff(53.f*(texture+.17f*sinf(4.f*layer+phase)));
        float density = mass*(.1f+.95f*mist+3.4f*skin+.86f*veins);
        float opacity = 1.f-expf(-spacing*density*2.4f);
        float weight = transmission*opacity;
        float heat = temperature*temperature;
        result = illuminate(result,cold,weight*(.11f+mist*.54f+veins*.68f)*(1.15f-heat));
        result = illuminate(result,warm,weight*heat*(.24f+skin*1.45f+.65f*veins));
        result = illuminate(result,plasma,weight*skin*(.18f+veins*4.f)*(.3f+heat));
        transmission *= 1.f-opacity;
        if (transmission < .005f) break;
    }
    return illuminate(result,plasma,transmission*stardust(x,y,48.f,key+83)*.38f);
}

#include "devil.h"

FIELD Radiance volumePixel(int x, int y, int w, int h, int samples, uint64_t seed, int event) {
    uint32_t key = scramble((uint32_t)seed) ^ scramble((uint32_t)(seed >> 32)+941u);
    uint32_t history = scramble((uint32_t)(seed >> 32) ^ scramble(key+57u));
    uint32_t pixel = latticeKey(x,y,key);
    float scale = 2.f/(float)(w<h?w:h);
    Radiance total = light(0,0,0);
    for (int s=0; s<samples; ++s) {
        float u = (x+unitRandom(pixel+3u*s)-.5f*w)*scale;
        float v = (.5f*h-y-unitRandom(pixel+3u*s+1u))*scale;
        float jitter = (s+unitRandom(pixel+3u*s+2u))/samples;
        Radiance sample = event == 9 ? devilSample(u,v,jitter,key,history)
                                     : deepSample(u,v,jitter,key,history);
        total = illuminate(total,sample,1.f);
    }
    return light(total.r/samples,total.g/samples,total.b/samples);
}
