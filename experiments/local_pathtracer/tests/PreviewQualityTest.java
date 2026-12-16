package ru.zamer.pathtracer;

public final class PreviewQualityTest {
    private static void check(boolean b){if(!b)throw new AssertionError();}
    public static void main(String[] args){
        check(PreviewQuality.dimension(2345,1)==2345);
        check(PreviewQuality.dimension(2345,2)==1993);
        check(PreviewQuality.dimension(2345,3)==1642);
        check(PreviewQuality.dimension(1000,4)==550);
        check(PreviewQuality.dimension(1000,5)==450);
        check(PreviewQuality.dimension(1,3)==1);
        for(int i=0;i<8;i++){
            float x=PreviewQuality.jitter(i,2),y=PreviewQuality.jitter(i,3);
            check(x>=-.5f&&x<.5f&&y>=-.5f&&y<.5f);
            check(x==PreviewQuality.jitter(i+8,2));
            for(int j=0;j<i;j++)check(x!=PreviewQuality.jitter(j,2));
        }
        check(PreviewQuality.currentWeight(0)==1f);
        check(PreviewQuality.currentWeight(1)==.5f);
        check(PreviewQuality.currentWeight(7)==.125f);
        check(PreviewQuality.currentWeight(8)==.125f);
        double mean=0;
        for(int i=0;i<8;i++){float w=PreviewQuality.currentWeight(i);mean=mean*(1-w)+i*w;}
        check(Math.abs(mean-3.5)<1e-6);
        System.out.println("PREVIEW_QUALITY_OK");
    }
}
