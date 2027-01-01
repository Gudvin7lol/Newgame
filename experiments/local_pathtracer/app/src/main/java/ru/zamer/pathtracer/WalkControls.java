package ru.zamer.pathtracer;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Color;
import android.view.MotionEvent;
import android.view.View;

/** Independent pointer ownership for movement and look. No per-frame GL calls. */
final class WalkControls extends View {
    interface Listener {
        void move(float forward,float side);
        void look(float dx,float dy);
        default void tap(float u,float v){}
    }
    private final Listener listener;
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float density;
    private int moveId=-1,lookId=-1;
    private float knobX,knobY,lastX,lastY;
    private boolean cashmereStyle,armed;
    private float downX,downY;
    private long lookDownTime;
    void setCashmereStyle(boolean value){cashmereStyle=value;invalidate();}
    WalkControls(Context context,Listener listener){
        super(context);this.listener=listener;density=getResources().getDisplayMetrics().density;
        setContentDescription("Прогулка: левый джойстик, справа обзор");
        setFocusable(true);setClickable(true);
    }
    private float radius(){return Math.min(59*density,Math.min(getWidth(),getHeight())*.22f);}
    private float stickX,stickY;
    private boolean inMoveArea(float x,float y){
        float r=radius();
        return Math.hypot(x-centerX(),y-centerY())<=1.12f*r ||
            (cashmereStyle && x<Math.min(getWidth()*.44f,centerX()+r*1.65f) && y>centerY()-1.85f*r);
    }
    private float centerX(){return radius()+16*density;}
    private float centerY(){return getHeight()-radius()-16*density;}
    @Override protected void onDraw(Canvas c){
        super.onDraw(c);
        float r=radius(),x=moveId<0?centerX():stickX,y=moveId<0?centerY():stickY;
        if(r<=0)return;
        if(cashmereStyle){
            paint.setStyle(Paint.Style.FILL);paint.setColor(0xa628231f);c.drawCircle(x,y,r,paint);
            paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(density);paint.setColor(0xbbe3c5a2);c.drawCircle(x,y,r,paint);
            for(int i=0;i<4;i++){double a=i*Math.PI*.5;float dx=(float)Math.cos(a),dy=(float)Math.sin(a);
                c.drawLine(x+dx*r*.77f,y+dy*r*.77f,x+dx*r*.88f,y+dy*r*.88f,paint);}
            paint.setStyle(Paint.Style.FILL);paint.setColor(moveId<0?0xcce3c5a2:0xffe3c5a2);
            c.drawCircle(x+knobX*r,y+knobY*r,r*.36f,paint);return;
        }
        paint.setStyle(Paint.Style.FILL);paint.setColor(Color.argb(76,15,20,26));c.drawCircle(x,y,r,paint);
        paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(1.5f*density);paint.setColor(Color.argb(120,255,255,255));c.drawCircle(x,y,r,paint);
        paint.setStyle(Paint.Style.FILL);paint.setColor(Color.argb(moveId<0?115:190,222,215,203));
        c.drawCircle(x+knobX*r,y+knobY*r,r*.37f,paint);
        paint.setTextSize(11*density);paint.setTextAlign(Paint.Align.CENTER);paint.setColor(Color.argb(165,255,255,255));
        c.drawText("ДВИЖЕНИЕ",x,y-r-7*density,paint);
    }
    private void moveAt(float x,float y){
        float r=Math.max(radius()*.79f,1),dx=(x-stickX)/r,dy=(y-stickY)/r;
        float length=(float)Math.hypot(dx,dy),visual=Math.max(1f,length);
        knobX=.62f*dx/visual;knobY=.62f*dy/visual;
        float scale=WalkCamera.axisScale(length);
        listener.move(-dy*scale,dx*scale);invalidate();
    }
    private void release(int id){
        if(id==moveId){moveId=-1;knobX=knobY=0;listener.move(0,0);invalidate();}
        if(id==lookId){lookId=-1;armed=false;}
    }
    void cancelInput(){
        armed=false;moveId=lookId=-1;knobX=knobY=0;listener.move(0,0);invalidate();
    }
    @Override public boolean onTouchEvent(MotionEvent event){
        int action=event.getActionMasked(),i=event.getActionIndex();
        final int slop=android.view.ViewConfiguration.get(getContext()).getScaledTouchSlop();
        if(event.getPointerCount()>2)armed=false;
        if(action==MotionEvent.ACTION_DOWN||action==MotionEvent.ACTION_POINTER_DOWN){
            if(action==MotionEvent.ACTION_DOWN)cancelInput();
            float x=event.getX(i),y=event.getY(i);
            int id=event.getPointerId(i);
            if(moveId<0&&inMoveArea(x,y)){
                stickX=centerX();stickY=centerY();
                if(cashmereStyle && Math.hypot(x-stickX,y-stickY)>radius()){
                    stickX=Math.max(radius(),Math.min(getWidth()-radius(),x));
                    stickY=Math.max(radius(),Math.min(getHeight()-radius(),y));
                }
                moveId=id;moveAt(x,y);
            }else if(lookId<0){
                lookId=id;lastX=downX=x;lastY=downY=y;
                lookDownTime=event.getEventTime();
                armed=cashmereStyle&&!inMoveArea(x,y)&&event.getPointerCount()<=2;
            }
        }else if(action==MotionEvent.ACTION_MOVE){
            int m=event.findPointerIndex(moveId);
            if(m>=0)moveAt(event.getX(m),event.getY(m));
            int l=event.findPointerIndex(lookId);
            if(l>=0){
                float x=event.getX(l),y=event.getY(l);
                if(armed){
                    if(Math.hypot(x-downX,y-downY)<=slop)return true;
                    armed=false;
                    // Discard only the touch slop, not the whole first turn.
                    float f=slop/(float)Math.hypot(x-downX,y-downY);
                    lastX=downX+(x-downX)*f;lastY=downY+(y-downY)*f;
                }
                float span=Math.max(1f,Math.min(getWidth(),getHeight()));
                float sensitivity=cashmereStyle?2.55f/span:.0045f/Math.max(1f,density);
                listener.look((x-lastX)*sensitivity,(y-lastY)*sensitivity*(cashmereStyle?.68f:1f));
                lastX=x;lastY=y;
            }
        }else if(action==MotionEvent.ACTION_UP||action==MotionEvent.ACTION_POINTER_UP){
            if(armed&&event.getPointerId(i)==lookId&&event.getEventTime()-lookDownTime<500&&
                Math.hypot(event.getX(i)-downX,event.getY(i)-downY)<=slop){
                listener.tap(downX/Math.max(1,getWidth()),downY/Math.max(1,getHeight()));
            }
            release(event.getPointerId(i));
            if(action==MotionEvent.ACTION_UP){cancelInput();performClick();}
        }else if(action==MotionEvent.ACTION_CANCEL)cancelInput();
        return true;
    }
    @Override public boolean performClick(){super.performClick();return true;}
}

