package ru.zamer.pathtracer;

/** Display-only filter policy. Does not modify accumulated radiance or sampling. */
final class DenoisePolicy {
    private DenoisePolicy() {}
    static int filter(int mode,int samples,boolean finished) {
        if(samples<4||mode==0)return 0;
        if(finished)return Math.min(mode,2);
        // Keep legacy OFF/Basic/Multi behavior unchanged. Live is opt-in.
        // A 3x3 bilateral pass is cheaper than applying the full multiscale
        // spatial filter on every progressive preview frame.
        return mode==3?1:0;
    }
}
