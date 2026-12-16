package ru.zamer.pathtracer;

/** P88: bounded reuse of stationary-view camera effects, not temporal AA. */
final class CameraReuse {
    static boolean refresh(boolean enabled,boolean valid,boolean stationary,long elapsedNs){
        return !enabled||!valid||!stationary||elapsedNs<0||elapsedNs>=100_000_000L;
    }
    static float elapsedSeconds(long now,long previous){
        return previous==0?1f/30f:Math.max(.001f,Math.min(.1f,(now-previous)/1e9f));
    }
}
