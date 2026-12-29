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
    void setCashmereStyle(boolean value){cashmereStyle=value;invalidate();}
    WalkControls(Context context,Listener listener){
        super(context);this.listener=listener;density=getResources().getDisplayMetrics().density;
        setContentDescription("Прогулка: левый джойстик, справа обзор");
        setFocusable(true);setClickable(true);
    }
    private float radius(){return Math.min(55*density,Math.min(getWidth(),getHeight())*.23f);}
    private float centerX(){return radius()+16*density;}
    private float centerY(){return getHeight()-radius()-16*density;}
    @Override protected void onDraw(Canvas c){
        super.onDraw(c);
        float r=radius(),x=centerX(),y=centerY();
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
        float r=Math.max(radius(),1),dx=(x-centerX())/r,dy=(y-centerY())/r;
        float length=(float)Math.hypot(dx,dy),visual=Math.max(1f,length);
        knobX=dx/visual;knobY=dy/visual;
        float scale=WalkCamera.axisScale(length);
        listener.move(-dy*scale,dx*scale);invalidate();
    }
    private void release(int id){
        if(id==moveId){moveId=-1;knobX=knobY=0;listener.move(0,0);invalidate();}
        if(id==lookId)lookId=-1;
    }
    void cancelInput(){
        moveId=lookId=-1;knobX=knobY=0;listener.move(0,0);invalidate();
    }
    @Override public boolean onTouchEvent(MotionEvent event){
        int action=event.getActionMasked(),i=event.getActionIndex();
        if(action==MotionEvent.ACTION_DOWN){
            downX=event.getX();downY=event.getY();
            armed=cashmereStyle&&Math.hypot(downX-centerX(),downY-centerY())>radius()*1.25f;
        }
        if(event.getPointerCount()>1||action==MotionEvent.ACTION_CANCEL||
            Math.hypot(event.getX()-downX,event.getY()-downY)>android.view.ViewConfiguration.get(getContext()).getScaledTouchSlop())armed=false;
        if(armed&&action==MotionEvent.ACTION_MOVE)return true;
        if(armed&&action==MotionEvent.ACTION_UP&&event.getEventTime()-event.getDownTime()<500)
            listener.tap(downX/Math.max(1,getWidth()),downY/Math.max(1,getHeight()));
        if(action==MotionEvent.ACTION_DOWN||action==MotionEvent.ACTION_POINTER_DOWN){
            if(action==MotionEvent.ACTION_DOWN)cancelInput();
            float x=event.getX(i),y=event.getY(i);
            int id=event.getPointerId(i);
            // Capture only when the touch begins on the stick. Subsequent
            // motion is routed by pointer ID, even after crossing the screen.
            if(moveId<0&&Math.hypot(x-centerX(),y-centerY())<=radius()*1.25f){
                moveId=id;moveAt(x,y);
            }else if(lookId<0){lookId=id;lastX=x;lastY=y;}
        }else if(action==MotionEvent.ACTION_MOVE){
            int m=event.findPointerIndex(moveId);
            if(m>=0)moveAt(event.getX(m),event.getY(m));
            int l=event.findPointerIndex(lookId);
            if(l>=0){
                float x=event.getX(l),y=event.getY(l);
                float sensitivity=.0045f/Math.max(1f,density);
                listener.look((x-lastX)*sensitivity,(y-lastY)*sensitivity);
                lastX=x;lastY=y;
            }
        }else if(action==MotionEvent.ACTION_UP||action==MotionEvent.ACTION_POINTER_UP){
            release(event.getPointerId(i));
            if(action==MotionEvent.ACTION_UP){cancelInput();performClick();}
        }else if(action==MotionEvent.ACTION_CANCEL)cancelInput();
        return true;
    }
    @Override public boolean performClick(){super.performClick();return true;}
}

