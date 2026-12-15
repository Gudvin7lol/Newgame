package ru.zamer.pathtracer;
public final class WalkRenderBudgetTest {
    static void check(boolean b){if(!b)throw new AssertionError();}
    public static void main(String[] args){
        WalkRenderBudget b=new WalkRenderBudget();
        check(!b.update(true,0,0,0,0,0));
        check(b.update(true,.02f,0,0,0,16_000_000));
        check(b.update(true,.02f,0,0,0,295_000_000));
        check(!b.update(true,.02f,0,0,0,296_000_000));
        check(b.update(true,.02f,0,.03f,0,300_000_000));
        check(!b.update(false,.02f,0,.03f,0,301_000_000));
        check(!b.update(true,.02f,0,.03f,0,302_000_000));
        check(WalkRenderBudget.volume(true,2)==1);
        check(WalkRenderBudget.volume(true,0)==0);
        check(WalkRenderBudget.volume(false,2)==2);
        b.reset();check(!b.update(true,0,0,3.1415f,0,1));
        check(!b.update(true,0,0,-3.1415f,0,2));
        System.out.println("WALK_RENDER_BUDGET_OK");
    }
}
