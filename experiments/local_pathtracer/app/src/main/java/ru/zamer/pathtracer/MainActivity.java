package ru.zamer.pathtracer;

import android.app.Activity;
import android.os.Bundle;
import android.opengl.GLES30;
import android.opengl.GLSurfaceView;
import android.graphics.Color;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

public final class MainActivity extends Activity {
    private GLSurfaceView surface;
    private TextView status;
    private TraceRenderer renderer;
    private float lastX,lastY;
    private boolean pinching,photoStarted;
    private float scaleFocusX,scaleFocusY;
    private android.view.ScaleGestureDetector projectScale;
    private boolean walkUi=false,projectMode=false,elevationMode=false;
    private CashmereProjectChrome projectChrome;
    private volatile TextView openingCover;
    private void revealProject(){
        final TextView cover=openingCover;
        if(cover==null)return;
        openingCover=null;
        cover.postOnAnimation(()->cover.postOnAnimation(()->{projectChrome.ready();cover.animate()
            .alpha(0f).setDuration(380).setInterpolator(new android.view.animation.AccelerateDecelerateInterpolator())
            .withEndAction(()->viewport.removeView(cover)).start();}));
    }
    private int projectUiMode=0,projectQuality=TestPreset.DEFAULT,projectPhotoQuality=1;
    private android.widget.FrameLayout viewport;
    private WalkControls walkPad;
    private volatile float sensitivity=1f;
    private android.view.View directionPad;

    private void movementSettings(){
        android.content.SharedPreferences prefs=getSharedPreferences("walk",MODE_PRIVATE);
        projectChrome.showQualitySheet("Управление","Для всех проектов",
          new String[]{"Скорость шага","Чувствительность"},
          new String[]{"Движение джойстиком","Поворот камеры"},-1,index->{
            String key=index==0?"speed":"look";
            float value=prefs.getFloat(key,1f);
            projectChrome.showQualitySheet(index==0?"Скорость шага":"Чувствительность","Выбери удобный темп",
              new String[]{"Спокойно","Обычно","Быстро"},new String[]{"× 0,65","× 1","× 1,45"},
              value<1?0:value>1?2:1,choice->{
                float factor=choice==0?.65f:choice==2?1.45f:1f;
                prefs.edit().putFloat(key,factor).apply();
                if(index==0)submit(()->renderer.walk.speedFactor=factor);else sensitivity=factor;
              });
          });
    }

    private void closeDirection(){
        if(directionPad==null)return;
        viewport.removeView(directionPad);
        directionPad=null;
    }

    private void chooseDirection(){
        closeDirection();
        submit(()->{
            if(!renderer.topView())renderer.toggleTop();
            runOnUiThread(()->projectChrome.topState(true));
        });
        directionPad=new android.view.View(this){
            final android.graphics.Paint ink=new android.graphics.Paint(1);
            float x,y,ex,ey;
            boolean aiming;
            @Override protected void onDraw(android.graphics.Canvas c){
                ink.setColor(0xe0362920);ink.setStyle(android.graphics.Paint.Style.FILL);
                c.drawRoundRect(dp(14),dp(14),getWidth()-dp(14),dp(58),dp(15),dp(15),ink);
                ink.setTextSize(dp(14));ink.setTextAlign(android.graphics.Paint.Align.CENTER);
                ink.setColor(0xffffebce);
                c.drawText("Потяни от точки старта по ходу взгляда",getWidth()/2f,dp(41),ink);
                if(!aiming)return;
                ink.setColor(0xffcf6e26);ink.setStrokeWidth(dp(4));
                c.drawCircle(x,y,dp(7),ink);c.drawLine(x,y,ex,ey,ink);
                double a=Math.atan2(ey-y,ex-x);
                for(double d:new double[]{-.48,.48})c.drawLine(ex,ey,ex-dp(15)*(float)Math.cos(a+d),ey-dp(15)*(float)Math.sin(a+d),ink);
            }
            @Override public boolean onTouchEvent(MotionEvent e){
                if(e.getPointerCount()>1||e.getActionMasked()==MotionEvent.ACTION_CANCEL){aiming=false;invalidate();return true;}
                ex=e.getX();ey=e.getY();
                if(e.getActionMasked()==MotionEvent.ACTION_DOWN){x=ex;y=ey;aiming=true;}
                if(aiming&&e.getActionMasked()==MotionEvent.ACTION_UP){
                    aiming=false;
                    if(Math.hypot(ex-x,ey-y)>dp(16)){
                        float px=(x-getWidth()*.5f)/getHeight(),pz=y/getHeight()-.5f;
                        float angle=(float)Math.atan2(ex-x,y-ey);
                        submit(()->{
                            if(!renderer.topView()||renderer.projectScene==null)return;
                            float mx=renderer.eyeX()+px*2*renderer.topHalfHeight(),mz=renderer.eyeZ()+pz*2*renderer.topHalfHeight();
                            if(!renderer.projectScene.clear(mx,mz)){renderer.tip("Выбери свободное место внутри комнаты");return;}
                            renderer.walk.x=mx;renderer.walk.z=mz;
                            renderer.interiorYaw=angle;renderer.interiorPitch=-.12f;
                            renderer.startPose=new float[]{mx,mz,angle};
                            runOnUiThread(()->{if(directionPad==this)selectProjectMode(1);});
                        });
                    }
                }
                invalidate();return true;
            }
        };
        viewport.addView(directionPad,new android.widget.FrameLayout.LayoutParams(-1,-1));
    }
    private Button walkButton;
    private int viewMode=1;
    private String fullStatus="";
    private boolean engineeringVisible=false;
    private final android.os.Handler uiHandler=new android.os.Handler(android.os.Looper.getMainLooper());
    private final Runnable settle=()->submit(()->{renderer.moving=false;renderer.reset();});
    private int quality=4, sampleChoice=4;
    private static final int[] WIDTHS={320,640,960,1280,1920,2560,3840};
    private static final int[] SAMPLES={8,16,32,64,128,256,512,1024,2048,4096};
    private boolean paused=false;
    private int lightingMode=0;
    private final String vertex="#version 300 es\nvoid main(){ vec2 p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2)); gl_Position=vec4(p*2.0-1.0,0,1); }";

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        projectMode=getIntent().getBooleanExtra("zamer.project.scene",false);
        elevationMode=projectMode&&getIntent().getBooleanExtra("zamer.project.elevation",false);
        setRequestedOrientation(projectMode?android.content.pm.ActivityInfo.SCREEN_ORIENTATION_PORTRAIT:android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        LinearLayout root=new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.rgb(20,22,25));
        status=new TextView(this);
        status.setTextColor(Color.WHITE);
        status.setTextSize(13);
        status.setSingleLine(true);
        status.setEllipsize(android.text.TextUtils.TruncateAt.END);
        status.setPadding(16,8,16,8);
        status.setText(projectMode?"ZAMER P91 PROJECT · запуск GPU":"ZAMER P91 · запуск GPU");
        status.setOnClickListener(v->new android.app.AlertDialog.Builder(this).setTitle("Диагностика P91")
            .setMessage(fullStatus.isEmpty()?status.getText():fullStatus)
            .setNeutralButton("Копировать",(dialog,which)->{
                android.content.ClipboardManager clipboard=(android.content.ClipboardManager)getSystemService(CLIPBOARD_SERVICE);
                if(clipboard!=null)clipboard.setPrimaryClip(android.content.ClipData.newPlainText("ZAMER P90",fullStatus.isEmpty()?status.getText():fullStatus));
            }).setPositiveButton("Закрыть",null).show());
        root.addView(status);
        surface=new GLSurfaceView(this);
        surface.setEGLContextClientVersion(3);
        surface.setEGLConfigChooser(8,8,8,8,16,0);
        renderer=new TraceRenderer();
        sensitivity=getSharedPreferences("walk",MODE_PRIVATE).getFloat("look",1f);
        renderer.walk.speedFactor=getSharedPreferences("walk",MODE_PRIVATE).getFloat("speed",1f);
        renderer.configureTestPreset(TestPreset.of(TestPreset.DEFAULT));
        if(projectMode){renderer.requestedWidth=960;renderer.requestedSamples=32;renderer.reconstruct=false;renderer.fsr=true;renderer.denoiseMode=3;}
        surface.setRenderer(renderer);
        surface.setRenderMode(GLSurfaceView.RENDERMODE_WHEN_DIRTY);
        viewport=new android.widget.FrameLayout(this);
        viewport.addView(surface,new android.widget.FrameLayout.LayoutParams(-1,-1));
        root.addView(viewport,new LinearLayout.LayoutParams(-1,0,1));
        walkPad=new WalkControls(this,new WalkControls.Listener(){
            @Override public void move(float forward,float side){
                submit(()->{renderer.walkForward=forward;renderer.walkSide=side;});
            }
            @Override public void tap(float u,float v){
                if(projectMode&&projectUiMode==1)submit(()->renderer.tapWalk(u,v));
            }
            @Override public void look(float dx,float dy){
                submit(()->{
                    if(projectMode&&projectUiMode==1){
                        renderer.pendingPan+=dx*sensitivity;renderer.pendingTilt+=dy*sensitivity;
                    }else{
                        renderer.yaw=(float)Math.IEEEremainder(renderer.yaw+dx,2*Math.PI);
                        renderer.pitch=Math.max(-1.25f,Math.min(1.25f,renderer.pitch+dy));
                    }
                    renderer.aaSamples=renderer.aaPhase=0;
                });
            }
        });
        viewport.addView(walkPad,new android.widget.FrameLayout.LayoutParams(-1,-1));
        walkPad.setVisibility(android.view.View.GONE);
        LinearLayout bar=new LinearLayout(this);
        bar.setGravity(Gravity.CENTER);
        android.widget.HorizontalScrollView controls=new android.widget.HorizontalScrollView(this);
        controls.setFillViewport(true);controls.setHorizontalScrollBarEnabled(false);
        controls.addView(bar);
        LinearLayout simple=new LinearLayout(this);simple.setGravity(Gravity.CENTER);
        root.addView(simple);root.addView(controls);controls.setVisibility(android.view.View.GONE);
        button(bar,"Сброс",()->submit(()->renderer.homeCamera()));
        Button light=button(bar,"День",()->{});
        light.setOnClickListener(v->{
            lightingMode=(lightingMode+1)%3;int value=lightingMode;
            light.setText(new String[]{"День","Смешанный","Вечер"}[value]);
            submit(()->{renderer.lightingMode=value;renderer.lamp=value!=0;renderer.taaValid=false;renderer.screenGiSamples=0;renderer.volumeKey=-1;renderer.exposureValid=false;renderer.reset();});
        });
        Button q=button(bar,"1920 px",()->{});
        q.setOnClickListener(v->{
            String[] labels={"320 px","640 px","960 px","1280 px","1920 px","2560 px","3840 px"};
            new android.app.AlertDialog.Builder(this).setTitle("Ширина рендера").setSingleChoiceItems(labels,quality,(dialog,which)->{
                quality=which;int width=WIDTHS[which];q.setText(labels[which]);
                submit(()->{renderer.requestedWidth=width;renderer.resize();});dialog.dismiss();
            }).setNegativeButton("Отмена",null).show();
        });
        Button s=button(bar,"128 spp",()->{});
        s.setOnClickListener(v->{
            sampleChoice=(sampleChoice+1)%SAMPLES.length;int count=SAMPLES[sampleChoice];s.setText(count+" spp");
            submit(()->{renderer.requestedSamples=count;renderer.reset();});
        });
        Button dn=button(bar,"DN Multi",()->{});
        dn.setOnClickListener(v->submit(()->{
            renderer.denoiseMode=(renderer.denoiseMode+1)%4;
            renderer.denoise=renderer.denoiseMode!=0;
            int mode=renderer.denoiseMode;runOnUiThread(()->dn.setText(new String[]{"DN OFF","DN Basic","DN Multi","DN Live"}[mode]));
        }));
        Button profile=button(bar,"QUALITY CUSTOM",()->{});
        Button walkFx=button(bar,"WALK FX AUTO",()->{});
        walkFx.setOnClickListener(v->submit(()->{
            renderer.walkFxAuto=!renderer.walkFxAuto;
            boolean enabled=renderer.walkFxAuto;
            runOnUiThread(()->{walkFx.setText(enabled?"WALK FX AUTO":"WALK FX FULL");profile.setText("Вручную");});
        }));
        Button autoFx=button(bar,"AUTO FX OFF",()->{});
        autoFx.setOnClickListener(v->submit(()->{
            renderer.autoEffects=!renderer.autoEffects;renderer.adaptiveEffects.reset();
            renderer.taaValid=false;renderer.aaSamples=renderer.aaPhase=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean enabled=renderer.autoEffects;
            runOnUiThread(()->{autoFx.setText(enabled?"AUTO FX ON":"AUTO FX OFF");profile.setText("Вручную");});
        }));
        Button mesh=button(bar,"GLB",()->{});
        mesh.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.meshMode=!renderer.meshMode;
            boolean enabled=renderer.meshMode;
            runOnUiThread(()->mesh.setText(enabled?"GLB":"Боксы"));
            renderer.reset();
        }));
        Button mode=button(bar,"Фото",()->{});
        mode.setOnClickListener(v->{
            viewMode=viewMode==2?1:2;int value=viewMode;
            mode.setText(value==2?"3D":"Фото");
            if(value==2)setWalkUi(false);
            submit(()->{renderer.mode=value;renderer.lastGameFrame=0;renderer.frameStats.reset();renderer.adaptivePreview.resetWindow();renderer.adaptiveEffects.resetWindow();renderer.reset();});
        });
        Button photoMaterial=button(bar,"PHOTO P57",()->{});
        photoMaterial.setOnClickListener(v->submit(()->{
            renderer.photoMaterialMode=(renderer.photoMaterialMode+1)%4;renderer.reset();
            int value=renderer.photoMaterialMode;
            runOnUiThread(()->photoMaterial.setText(new String[]{"PHOTO A","PHOTO P55","PHOTO P56","PHOTO P57"}[value]));
        }));
        Button legacyMode=button(bar,"Авто RT/Фото",()->{viewMode=0;mode.setText("Фото");setWalkUi(false);submit(()->{renderer.mode=0;renderer.lastGameFrame=0;renderer.reset();});});
        Button material=button(bar,"PBR P75",()->{});
        material.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.gameMaterials=(renderer.gameMaterials+1)%19;
            int m=renderer.gameMaterials;renderer.lastPreviewReport=0;renderer.previewFrames=0;renderer.aaSamples=0;renderer.aaPhase=0;
            runOnUiThread(()->material.setText(new String[]{"PBR A","PBR P7","PBR P8","PBR P9","PBR P12","PBR P15","PBR P16","PBR P17","PBR P21","PBR P29","PBR P30","PBR P45","PBR P46","PBR P53","PBR P61","PBR P63","PBR P64","PBR P68","PBR P75"}[m]));
        }));
        Button aa=button(bar,"AA OFF",()->{});
        aa.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.previewQuality=(renderer.previewQuality+1)%5;
            renderer.adaptivePreview.resetAt(renderer.previewQuality==4?3:2);renderer.adaptiveEffects.resetWindow();renderer.lastGameFrame=0;
            renderer.aaSamples=0;renderer.aaPhase=0;
            renderer.lastPreviewReport=0;renderer.previewFrames=0;
            int value=renderer.previewQuality;
            runOnUiThread(()->aa.setText(new String[]{"AA OFF","AA 100%","AA 85%","AA 70%","AA AUTO"}[value]));
        }));
        Button up=button(bar,"UPSCALE A",()->{});
        up.setOnClickListener(v->submit(()->{
            renderer.gameUpscale=(renderer.gameUpscale+1)%3;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            int value=renderer.gameUpscale;
            runOnUiThread(()->{up.setText(new String[]{"UPSCALE A","FSR EASU","FSR EASU+RCAS"}[value]);profile.setText("Вручную");});
        }));
        Button taa=button(bar,"TAA A",()->{});
        taa.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            int next=renderer.taaRequested?(renderer.taaAdvanced?1:0):2;
            renderer.taaRequested=next!=0;renderer.taaAdvanced=next==2;
            renderer.taaValid=false;renderer.taaPhase=0;
            renderer.aaSamples=renderer.aaPhase=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            runOnUiThread(()->taa.setText(new String[]{"TAA A","TAA P31","TAA P54"}[next]));
        }));
        Button hdr=button(bar,"HDR OFF",()->{});
        hdr.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.hdrMode=(renderer.hdrMode+1)%4;
            int value=renderer.hdrMode;
            renderer.lastGameFrame=0;
            renderer.lastPreviewReport=0;renderer.previewFrames=0;
            runOnUiThread(()->hdr.setText(new String[]{"HDR OFF","HDR 0 EV","HDR +1 EV","HDR -1 EV"}[value]));
        }));
        Button camera=button(bar,"CAM OFF",()->{});
        camera.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.cameraMode=(renderer.cameraMode+1)%4;
            renderer.exposureValid=false;renderer.cameraTime=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            int value=renderer.cameraMode;
            runOnUiThread(()->camera.setText(new String[]{"CAM OFF","CAM AUTO","CAM BLOOM","CAM AUTO+B"}[value]));
        }));
        Button tone=button(bar,"TONE P71",()->{});
        tone.setOnClickListener(v->submit(()->{
            renderer.photographicTone=!renderer.photographicTone;
            renderer.exposureValid=false;renderer.cameraTime=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean enabled=renderer.photographicTone;
            runOnUiThread(()->{tone.setText(enabled?"TONE P71":"TONE A");profile.setText("Вручную");});
        }));
        Button glass=button(bar,"GLASS OFF",()->{});
        glass.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.glassMode=(renderer.glassMode+1)%3;
            renderer.aaSamples=renderer.aaPhase=0;renderer.taaValid=false;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            int value=renderer.glassMode;
            runOnUiThread(()->glass.setText(new String[]{"GLASS OFF","GLASS CLEAR","GLASS DOUBLE"}[value]));
        }));
        Button volume=button(bar,"VOL OFF",()->{});
        volume.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.volumeMode=(renderer.volumeMode+1)%3;
            renderer.volumeKey=-1;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            int value=renderer.volumeMode;
            runOnUiThread(()->volume.setText(new String[]{"VOL OFF","VOL LOW","VOL HIGH"}[value]));
        }));
        Button soft=button(bar,"SHADOW P37",()->{});
        soft.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            if(renderer.softWindow&&renderer.fastShadow){renderer.fastShadow=false;}
            else if(renderer.softWindow){renderer.softWindow=false;}
            else{renderer.softWindow=true;renderer.fastShadow=true;}
            renderer.aaSamples=renderer.aaPhase=0;renderer.taaValid=false;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            String label=renderer.softWindow?(renderer.fastShadow?"SHADOW P37":"SHADOW P26"):"SHADOW A";
            runOnUiThread(()->soft.setText(label));
        }));
        Button ao=button(bar,"AO A",()->{});
        ao.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.aoMode=(renderer.aoMode+1)%4;renderer.taaValid=false;
            renderer.aaSamples=renderer.aaPhase=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            int value=renderer.aoMode;
            runOnUiThread(()->ao.setText(new String[]{"AO A","AO HORIZON","AO OFF","AO P39"}[value]));
        }));
        Button giVis=button(bar,"GI VIS OFF",()->{});
        giVis.setOnClickListener(v->submit(()->{
            renderer.giVisibilityRequested=!renderer.giVisibilityRequested;
            renderer.taaValid=false;renderer.aaSamples=renderer.aaPhase=0;renderer.screenGiSamples=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean enabled=renderer.giVisibilityRequested;
            runOnUiThread(()->{giVis.setText(enabled?"GI VIS P44":"GI VIS OFF");profile.setText("Вручную");});
        }));
        Button gi=button(bar,"GI BAKED",()->{});
        gi.setOnClickListener(v->submit(()->{
            renderer.screenGiRequested=!renderer.screenGiRequested;
            if(renderer.screenGiRequested)renderer.aoMode=3;
            renderer.aaSamples=renderer.aaPhase=0;renderer.taaValid=false;renderer.screenGiSamples=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean enabled=renderer.screenGiRequested;
            runOnUiThread(()->{
                gi.setText(enabled?"GI P42":"GI BAKED");
                if(enabled)ao.setText("AO P39");
                profile.setText("Вручную");
            });
        }));
        Button ssr=button(bar,"SSR OFF",()->{});
        ssr.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.ssrRequested=!renderer.ssrRequested;
            renderer.aaSamples=renderer.aaPhase=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean enabled=renderer.ssrRequested;
            runOnUiThread(()->ssr.setText(enabled?"SSR ON":"SSR OFF"));
        }));
        Button ssrQuality=button(bar,"SSR HALF",()->{});
        ssrQuality.setOnClickListener(v->submit(()->{
            renderer.ssrHalf=!renderer.ssrHalf;
            renderer.taaValid=false;renderer.aaSamples=renderer.aaPhase=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean half=renderer.ssrHalf;
            runOnUiThread(()->{ssrQuality.setText(half?"SSR HALF":"SSR FULL");profile.setText("Вручную");});
        }));
        Button env=button(bar,"ENV A",()->{});
        env.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.photoEnvironment=!renderer.photoEnvironment;
            renderer.aaSamples=renderer.aaPhase=0;
            renderer.lastGameFrame=renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean enabled=renderer.photoEnvironment;
            runOnUiThread(()->env.setText(enabled?"ENV PHOTO":"ENV A"));
        }));
        Button hd=button(bar,"Мебель HD",()->{});
        hd.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.hdFurniture=!renderer.hdFurniture;
            renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean enabled=renderer.hdFurniture;
            runOnUiThread(()->hd.setText(enabled?"Мебель HD":"Мебель A"));
            renderer.reset();
        }));
        Button ref=button(bar,"REF RT −",()->{});
        ref.setOnClickListener(v->submit(()->{
            runOnUiThread(()->profile.setText("Вручную"));
            renderer.referenceFurniture=!renderer.referenceFurniture;
            renderer.lastPreviewReport=0;renderer.previewFrames=0;
            boolean enabled=renderer.referenceFurniture&&renderer.referenceReady();
            runOnUiThread(()->ref.setText(enabled?"REF RT ✓":renderer.referenceReady()?"REF RT −":"REF N/A"));
            renderer.reset();
        }));
        java.util.function.Consumer<TestPreset> syncPreset=p->{
            profile.setText(p.label);material.setText("PBR P75");
            aa.setText(new String[]{"AA OFF","AA 100%","AA 85%","AA 70%","AA AUTO"}[p.resolution]);
            taa.setText("TAA P54");hdr.setText("HDR 0 EV");
            camera.setText(new String[]{"CAM OFF","CAM AUTO","CAM BLOOM","CAM AUTO+B"}[p.camera]);tone.setText("TONE P71");
            glass.setText(new String[]{"GLASS OFF","GLASS CLEAR","GLASS DOUBLE"}[p.glass]);
            volume.setText(new String[]{"VOL OFF","VOL LOW","VOL HIGH"}[p.volume]);
            soft.setText(p.soft?"SHADOW P37":"SHADOW A");
            ao.setText(new String[]{"AO A","AO HORIZON","AO OFF","AO P39"}[p.ao]);
            gi.setText(p.ssgi?"GI P42":"GI BAKED");
            autoFx.setText(p.auto?"AUTO FX ON":"AUTO FX OFF");
            walkFx.setText(p.walkAuto?"WALK FX AUTO":"WALK FX FULL");
            giVis.setText(p.visibleGi?"GI VIS P44":"GI VIS OFF");
            ssr.setText(p.ssr?"SSR ON":"SSR OFF");ssrQuality.setText("SSR HALF");env.setText("ENV PHOTO");
            up.setText(new String[]{"UPSCALE A","FSR EASU","FSR EASU+RCAS"}[p.upscale]);
            mesh.setText("GLB");hd.setText("Мебель HD");ref.setText("REF RT −");
        };
        syncPreset.accept(TestPreset.of(TestPreset.DEFAULT));
        profile.setOnClickListener(v->new android.app.AlertDialog.Builder(this)
            .setTitle("Качество графики")
            .setItems(new String[]{"Быстро · 70%, минимум эффектов","Баланс · 45–100%, авто","Максимум · 100%, без снижения качества при ходьбе"},(dialog,which)->{
                TestPreset p=TestPreset.of(which);
                viewMode=1;mode.setText("Фото");syncPreset.accept(p);
                walkPad.cancelInput();
                paused=false;
                submit(()->{renderer.paused=false;renderer.configureTestPreset(p);renderer.reset();});
            }).setNegativeButton("Отмена",null).show());
        Button fast=button(bar,"Кэш ✓",()->{});
        fast.setOnClickListener(v->submit(()->{
            renderer.fastCache=!renderer.fastCache;
            boolean enabled=renderer.fastCache;
            runOnUiThread(()->fast.setText(enabled?"Кэш ✓":"Точный"));
            renderer.reset();
        }));
        Button hybridButton=button(bar,"Hybrid ✓",()->{});
        hybridButton.setOnClickListener(v->submit(()->{renderer.hybrid=!renderer.hybrid;boolean enabled=renderer.hybrid;runOnUiThread(()->hybridButton.setText(enabled?"Hybrid ✓":"Hybrid −"));renderer.reset();}));
        Button scale=button(bar,"RT 100%",()->{});
        scale.setOnClickListener(v->submit(()->{renderer.rtScale=(renderer.rtScale+1)%3;int value=renderer.rtScale;runOnUiThread(()->scale.setText(new String[]{"RT 100%","RT 50%","RT 25%"}[value]));renderer.resize();}));
        Button rec=button(bar,"Recon ✓",()->{});
        rec.setOnClickListener(v->submit(()->{renderer.reconstruct=!renderer.reconstruct;boolean b=renderer.reconstruct;runOnUiThread(()->rec.setText(b?"Recon ✓":"Recon −"));}));
        Button fs=button(bar,"FSR −",()->{});
        fs.setOnClickListener(v->submit(()->{renderer.fsr=!renderer.fsr;boolean b=renderer.fsr;runOnUiThread(()->fs.setText(b?"FSR ✓":"FSR −"));}));
        Button adapt=button(bar,"Адапт ✓",()->{});
        adapt.setOnClickListener(v->submit(()->{
            renderer.adaptive=!renderer.adaptive;
            boolean enabled=renderer.adaptive;
            runOnUiThread(()->adapt.setText(enabled?"Адапт ✓":"Фикс."));
            renderer.reset();
        }));
        Button p=button(bar,"Пауза",()->{});
        p.setOnClickListener(v->{paused=!paused;boolean value=paused;p.setText(paused?"Продолжить":"Пауза");submit(()->renderer.paused=value);});
        // Four primary controls. All individual experiments stay accessible
        // in the collapsible engineer strip without taking viewport space.
        for(Button b:new Button[]{profile,mode,light}){
            bar.removeView(b);
            simple.addView(b,new LinearLayout.LayoutParams(0,-2,1));
        }
        walkButton=button(simple,"Прогулка",()->{});
        walkButton.setLayoutParams(new LinearLayout.LayoutParams(0,-2,1.15f));
        walkButton.setOnClickListener(v->{
            if(viewMode!=1){viewMode=1;mode.setText("Фото");submit(()->{renderer.mode=1;renderer.reset();});}
            setWalkUi(!walkUi);
        });
        walkButton.setOnLongClickListener(v->{submit(()->renderer.homeCamera());return true;});
        Button engineering=button(simple,"⋯",()->{});
        engineering.setContentDescription("Инженерные настройки");
        engineering.setLayoutParams(new LinearLayout.LayoutParams(0,-2,.55f));
        engineering.setOnClickListener(v->{
            engineeringVisible=!engineeringVisible;
            controls.setVisibility(engineeringVisible?android.view.View.VISIBLE:android.view.View.GONE);
            engineering.setText(engineeringVisible?"×":"⋯");
            showStatus();
        });
        // Reset camera without opening the engineer panel.
        mode.setOnLongClickListener(v->{submit(()->renderer.homeCamera());return true;});
        projectScale=new android.view.ScaleGestureDetector(this,new android.view.ScaleGestureDetector.SimpleOnScaleGestureListener(){
            @Override public boolean onScaleBegin(android.view.ScaleGestureDetector detector){scaleFocusX=detector.getFocusX();scaleFocusY=detector.getFocusY();return projectMode&&projectUiMode==0;}
            @Override public boolean onScale(android.view.ScaleGestureDetector detector){
                if(!projectMode||projectUiMode!=0)return false;
                final float factor=detector.getScaleFactor();
                final float dx=detector.getFocusX()-scaleFocusX,dy=detector.getFocusY()-scaleFocusY;
                scaleFocusX=detector.getFocusX();scaleFocusY=detector.getFocusY();
                final float fx=scaleFocusX-surface.getWidth()*.5f,fy=scaleFocusY-surface.getHeight()*.5f;
                if(Float.isFinite(factor)&&factor>0)submit(()->{
                    float before=renderer.elevationView()?renderer.elevationHalf():renderer.topView()?renderer.topHalfHeight():0;
                    renderer.zoomPlan(factor);
                    float after=renderer.elevationView()?renderer.elevationHalf():renderer.topView()?renderer.topHalfHeight():0;
                    float ratio=after>0?before/after:1f;
                    renderer.panPlan(fx-(fx-dx)*ratio,fy-(fy-dy)*ratio);
                });
                return true;
            }
        });
        projectScale.setQuickScaleEnabled(false);
        surface.setOnTouchListener((v,e)->{
            if(projectMode&&projectUiMode==0){
                projectScale.onTouchEvent(e);
                if(e.getActionMasked()==MotionEvent.ACTION_CANCEL||e.getActionMasked()==MotionEvent.ACTION_UP){
                    renderer.touchActive=false;pinching=false;surface.requestRender();return true;
                }
                if(e.getPointerCount()>1){pinching=true;return true;}
                if(e.getActionMasked()==MotionEvent.ACTION_DOWN){pinching=false;lastX=e.getX();lastY=e.getY();renderer.touchActive=true;return true;}
                if(e.getActionMasked()==MotionEvent.ACTION_MOVE){
                    float dx=e.getX()-lastX,dy=e.getY()-lastY;lastX=e.getX();lastY=e.getY();
                    final float density=Math.max(1f,getResources().getDisplayMetrics().density);
                    if(!pinching)submit(()->renderer.rotatePlan(dx/density,dy/density));
                    // A pinch owns the whole contact sequence. Orbit resumes on the next down.
                    return true;
                }
                return true;
            }
            if(projectMode&&projectUiMode==2&&photoStarted)return true;
            if(e.getActionMasked()==MotionEvent.ACTION_DOWN){
                uiHandler.removeCallbacks(settle);lastX=e.getX();lastY=e.getY();
                renderer.touchActive=true;
                submit(()->{renderer.moving=true;renderer.reset();});return true;
            }
            if(e.getActionMasked()==MotionEvent.ACTION_MOVE){
                float dx=e.getX()-lastX,dy=e.getY()-lastY;lastX=e.getX();lastY=e.getY();
                submit(()->{
                    if(projectMode)renderer.rotateInterior(dx*.003f,dy*.003f);
                    else{renderer.yaw+=dx*.003f;renderer.pitch=Math.max(-1.25f,Math.min(1.25f,renderer.pitch+dy*.003f));renderer.reset();}
                });
            }else if(e.getActionMasked()==MotionEvent.ACTION_UP||e.getActionMasked()==MotionEvent.ACTION_CANCEL){
                renderer.touchActive=false;
                uiHandler.removeCallbacks(settle);uiHandler.postDelayed(settle,250);
            }
            return true;
        });
        if(android.os.Build.VERSION.SDK_INT>=30){
            getWindow().setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((view,insets)->{
                android.graphics.Insets bars=insets.getInsets(android.view.WindowInsets.Type.systemBars()|android.view.WindowInsets.Type.displayCutout());
                view.setPadding(bars.left,bars.top,bars.right,bars.bottom);
                return insets;
            });
        }
        if(projectMode){
            simple.setVisibility(android.view.View.GONE);
            controls.setVisibility(android.view.View.GONE);
            walkPad.setCashmereStyle(true);
            getWindow().setStatusBarColor(CashmereProjectChrome.BACKGROUND);
            getWindow().setNavigationBarColor(CashmereProjectChrome.BACKGROUND);
            projectChrome=new CashmereProjectChrome(this,root,viewport,status,new CashmereProjectChrome.Actions(){
                public void back(){finish();}
                public void quality(){showProjectQuality();}
                public void walkFromPlan(){chooseDirection();}
                public void movement(){movementSettings();}
                public void center(){submit(()->{renderer.homeCamera();if(renderer.planView())runOnUiThread(()->{if(!elevationMode){projectChrome.roofState(false);projectChrome.wallState(true);}});});}
                public void pause(){toggleProjectPause();}
                public void roof(){submit(()->{renderer.togglePlanRoof();boolean visible=renderer.planRoof;runOnUiThread(()->projectChrome.roofState(visible));});}
                public void top(){submit(()->{renderer.toggleTop();boolean top=renderer.topView();runOnUiThread(()->projectChrome.topState(top));});}
                public void walls(){submit(()->{renderer.planWalls=!renderer.planWalls;renderer.cameraTranslated();renderer.reset();boolean show=renderer.planWalls;runOnUiThread(()->projectChrome.wallState(show));});}
                public void freeWalk(){submit(()->{renderer.walk.freeWalk=!renderer.walk.freeWalk;boolean free=renderer.walk.freeWalk;runOnUiThread(()->projectChrome.walkState(free));});}
                public void tune(int power,int kelvin,boolean strip){
                    submit(()->{
                        if(renderer.projectScene==null)return;
                        WalkActions a=renderer.projectScene.actions;
                        a.intensity=power*.01f;a.kelvin=kelvin;
                        if(strip&&a.strips.isEmpty()&&!a.strip)renderer.tip("Добавь навесной шкаф Linea, Vitra или Corner");
                        a.strip=strip&&!a.strips.isEmpty();a.refresh(renderer.projectScene);
                        if(a.strip&&a.visible==16&&a.directions[63]!=64){
                            a.strip=false;renderer.tip("Для ленты выключи один светильник");
                        }
                        renderer.syncLights();
                    });
                }
                public void daylight(int choice){
                    submit(()->{renderer.lightingMode=choice;renderer.screenGiSamples=0;
                        renderer.exposureValid=false;renderer.taaValid=false;renderer.reset();});
                }
                public void lights(){submit(()->{
                    if(renderer.projectScene==null)return;
                    renderer.projectScene.actions.all(renderer.projectScene);
                    renderer.syncLights();
                });}
                public void nextSwitch(){submit(()->renderer.nextSwitch());}
                public void photo(){startOrEditPhoto();}
                public void save(){submit(()->renderer.exportProjectPhoto());}
                public void fullscreen(){projectChrome.toggleFullscreen();}
                public void select(int mode){if(!elevationMode)selectProjectMode(mode);}
            });
            if(elevationMode)projectChrome.elevationOnly();
            TextView cover=new TextView(this);
            cover.setGravity(Gravity.CENTER);cover.setTextSize(15);
            cover.setTextColor(CashmereProjectChrome.ACCENT);
            cover.setBackgroundColor(CashmereProjectChrome.BACKGROUND);
            cover.setText("Подготовка сцены…");
            cover.setClickable(true);
            cover.setElevation(dp(10));
            viewport.addView(cover,new android.widget.FrameLayout.LayoutParams(-1,-1));
            openingCover=cover;
        }
        setContentView(root);
    }
    private void selectProjectMode(int selected){
        closeDirection();
        if(selected==projectUiMode)return;
        if(android.os.Build.VERSION.SDK_INT<26 || android.animation.ValueAnimator.areAnimatorsEnabled()){
            viewport.animate().cancel();viewport.setAlpha(.76f);viewport.animate().alpha(1f).setDuration(210).start();
        }
        uiHandler.removeCallbacks(settle);renderer.touchActive=false;pinching=false;
        projectUiMode=selected;viewMode=1;paused=false;photoStarted=false;
        walkPad.cancelInput();
        walkUi=selected==1;
        walkPad.setVisibility(walkUi?android.view.View.VISIBLE:android.view.View.GONE);
        final int nativeMode=viewMode;
        submit(()->{
            renderer.walkEnabled=selected==1;renderer.stopWalk();
            renderer.setProjectView(selected);
            renderer.mode=nativeMode;renderer.paused=false;renderer.moving=false;
            renderer.lastGameFrame=0;renderer.frameStats.reset();
            renderer.adaptivePreview.resetWindow();renderer.adaptiveEffects.resetWindow();
            renderer.reset();
        });
        projectChrome.update(projectUiMode,false);
        projectChrome.photoState(false);
    }
    private void startOrEditPhoto(){
        if(projectUiMode!=2)return;
        if(!photoStarted&&!renderer.projectPhotoAvailable){
            android.widget.Toast.makeText(this,"Фоторендер недоступен. Проверьте загрузку сцены и доступную память.",android.widget.Toast.LENGTH_LONG).show();
            return;
        }
        uiHandler.removeCallbacks(settle);renderer.touchActive=false;
        photoStarted=!photoStarted;paused=false;final boolean render=photoStarted;
        submit(()->{
            if(render&&!renderer.preparePose()){
                runOnUiThread(()->{
                    photoStarted=false;projectChrome.photoState(false);
                    android.widget.Toast.makeText(this,"Не удалось обновить геометрию для фото",android.widget.Toast.LENGTH_LONG).show();
                });
                return;
            }
            renderer.smoothLook(true);renderer.mode=render?2:1;renderer.paused=false;renderer.moving=false;renderer.reset();});
        projectChrome.photoState(render);
        if(render)projectChrome.photoReady(false);
    }
    private void toggleProjectPause(){
        if(projectUiMode!=2||!photoStarted)return;
        paused=!paused;final boolean stop=paused;
        submit(()->renderer.paused=stop);
        projectChrome.update(projectUiMode,paused);
    }
    private void showProjectQuality(){
        final boolean photo=projectUiMode==2;
        String[] titles=photo?new String[]{"Быстро","Баланс","Детально","Большой кадр"}:new String[]{"Быстро","Баланс","Максимум"};
        String[] details=photo?new String[]{"720 px · 12 проходов","960 px · 32 прохода","1280 px · 64 прохода","1920 px · 96 проходов"}:
            new String[]{"Меньше эффектов, выше FPS","Адаптивное разрешение","Полное разрешение и эффекты"};
        projectChrome.showQualitySheet(photo?"Качество фоторендера":"Качество 3D",
            photo?"Разрешение по длинной стороне кадра":"Настройки действуют на текущую сцену",
            titles,details,photo?projectPhotoQuality:projectQuality,which->{
                if(photo){
                    projectPhotoQuality=which;projectChrome.setPhotoQuality(which);final int[] px={720,960,1280,1920},spp={12,32,64,96};
                    paused=false;photoStarted=false;projectChrome.update(projectUiMode,false);projectChrome.photoState(false);
                    submit(()->{renderer.mode=1;renderer.paused=false;renderer.requestedWidth=px[which];renderer.requestedSamples=spp[which];renderer.resize();});
                }else{
                    projectQuality=which;TestPreset preset=TestPreset.of(which);
                    submit(()->{renderer.configureTestPreset(preset);renderer.reset();});
                }
            });
    }
    @Override public void onBackPressed(){
        if(directionPad!=null){closeDirection();return;}
        if(projectMode&&projectChrome!=null&&projectChrome.isExpanded()){projectChrome.toggleFullscreen();return;}
        if(projectMode&&projectUiMode==2&&photoStarted){startOrEditPhoto();return;}
        if(projectMode&&!elevationMode&&projectUiMode!=0){selectProjectMode(0);return;}
        super.onBackPressed();
    }
    private int dp(int value){return Math.round(value*getResources().getDisplayMetrics().density);}
    private void setWalkUi(boolean enabled){
        walkPad.cancelInput();
        walkUi=enabled;walkPad.setVisibility(enabled?android.view.View.VISIBLE:android.view.View.GONE);
        if(walkButton!=null)walkButton.setText(enabled?"Стоп":"Прогулка");
        submit(()->{renderer.walkEnabled=enabled;renderer.stopWalk();});
    }
    private Button button(LinearLayout bar,String label,Runnable action){
        Button b=new Button(this);b.setText(label);b.setAllCaps(false);b.setOnClickListener(v->action.run());b.setMinWidth(0);b.setMinimumWidth(0);b.setPadding(10,0,10,0);bar.addView(b);return b;
    }
    private void submit(Runnable r){
        surface.queueEvent(()->{try{renderer.invalidateCameraReuse();r.run();}catch(Exception e){renderer.fail(e);}});
        surface.requestRender();
    }
    private void showStatus(){
        if(projectMode&&!fullStatus.contains(" · REALTIME · ")){
            String compact=fullStatus;
            if(fullStatus.contains(" spp · ")){
                String[] parts=fullStatus.split(" · ");
                for(String part:parts)if(part.contains(" spp")){compact="Фото · "+part;break;}
            }else if(fullStatus.contains("Кэш геометрии"))compact=fullStatus.substring(fullStatus.indexOf("Кэш геометрии"));
            else if(fullStatus.startsWith("Первый проход"))compact=fullStatus;
            else if(fullStatus.startsWith("GPU:"))compact=projectUiMode==2?"Подготовка фото":"Подготовка сцены";
            status.setText(compact.replaceFirst("^P91 · ",""));
            return;
        }
        if(engineeringVisible||!fullStatus.contains(" · REALTIME · ")){status.setText(fullStatus);return;}
        int at=fullStatus.indexOf(" · REALTIME · ");
        String[] parts=fullStatus.substring(at+" · REALTIME · ".length()).split(" · ");
        String shortStatus=(projectMode?"P91 PROJECT · ":"P91 · ")+(parts.length>0?parts[0]:"")+(parts.length>1?" · "+parts[1]:"");
        int fx=fullStatus.indexOf(" · FX AUTO ");
        if(fx>=0){int end=fullStatus.indexOf(" · ",fx+3);shortStatus+=end<0?fullStatus.substring(fx):fullStatus.substring(fx,end);}
        status.setText(projectMode?(projectUiMode==0?(elevationMode?"Ортографическая проекция":"План квартиры"):projectUiMode==1?"Прогулка · "+(parts.length>0?parts[0]:""):"Настройка кадра"):shortStatus+" · детали ↗");
    }
    private void report(String text){runOnUiThread(()->{fullStatus=text;showStatus();});}
    @Override protected void onPause(){if(walkPad!=null)walkPad.cancelInput();uiHandler.removeCallbacks(settle);renderer.touchActive=false;surface.queueEvent(()->{renderer.moving=false;renderer.stopWalk();renderer.reset();});super.onPause();surface.onPause();}
    @Override protected void onResume(){super.onResume();surface.onResume();surface.requestRender();}
    private String asset(String name)throws Exception{
        try(InputStream s=getAssets().open(name)){return new String(s.readAllBytes(),StandardCharsets.UTF_8);}
    }

    private final class TraceRenderer implements GLSurfaceView.Renderer {
        int photoMaterialMode=3;
        int trace,display,screenW,screenH,width,height,requestedWidth=1920,index=0,current=0,precision=0,requestedSamples=128;
        int rtScale=0;
        int fsrEasu,fsrRcas,fsrInput,fsrInputFbo,fsrOutput,fsrOutputFbo; boolean fsr=false;
        int guideFbo,guideZ,guideW,guideH,upscaleProgram; int[] fullGuide=new int[4]; boolean fullReady=false,reconstruct=true;
        int nodeCount,triangleCount,dataWidth,bvhTexture,triangleTexture;
        int hdNodeCount,hdBvhTexture,hdTriangleTexture;
        int aoProgram,aoFbo,aoTex,aoW,aoH;
        int shadowProgram,shadowFbo,shadowTex,lampShadowProgram,lampShadowKey=-1;
        int lightingMode=0;
        float pendingPan,pendingTilt;long lastLook;
        void rotateInterior(float dx,float dy){
            pendingPan+=dx;pendingTilt+=dy;
        }
        void smoothLook(boolean flush){
            if(!projectMode||planView()||mode!=1)return;
            long time=System.nanoTime();
            float dt=lastLook==0?1f/60f:Math.max(.001f,Math.min(.075f,(time-lastLook)*1e-9f));
            lastLook=time;
            float gain=flush?1:1-(float)Math.exp(-dt*38);
            if(Math.abs(pendingPan)+Math.abs(pendingTilt)<.00025f)gain=1;
            float dx=pendingPan*gain,dy=pendingTilt*gain;
            pendingPan-=dx;pendingTilt-=dy;
            if(dx==0&&dy==0)return;
            yaw+=dx;pitch=Math.max(-1.25f,Math.min(1.25f,pitch+dy));
            reset();
        }
        float dayScale(){return lightingMode==3?.012f:lightingMode==2?.08f:lightingMode==1?.65f:1f;}
        int shadowMesh=-1;
        int shadowAtlasTex,shadowAtlasFbo,atlasMesh=-1,skyProgram;
        int previewProgram,primaryProgram,convergeProgram,hybridProgram,cacheDepthBuffer,mode=0;
        boolean hybrid=true,hybridReady=false;
        int gameMaterials=18;
        int giVolume,reflectionTex,photoGi,photoReflection,environmentTex,giVisibilityTex;
        int combinedGi,photoCombinedGi;
        int mergedReflection,mergedReflectionEnvironment=-1,mergedReflectionFailedMask;
        int reflectionCombinedMode;
        boolean combinedGiActive;
        boolean giVisibilityRequested=false,giVisibilityActive=false;
        boolean photoEnvironment=false;
        float[] environmentDay={6f,7f,8f};
        int previewQuality=0,aaW,aaH,aaDepth,aaCurrent,aaSamples,aaPhase,aaTargetCount;
        int aaResolveProgram,aaPresentProgram;
        int gameUpscale=0,gameUpInput,gameUpInputFbo,gameUpOutput,gameUpOutputFbo;
        boolean gameUpActive=false,gameUpUnavailable=false;
        float gameRcasStops=1.25f;
        long gameRcasTime=0L;
        int[] aaTextures=new int[3],aaFbos=new int[3];
        boolean aaUnavailable=false,aaActive=false;
        int taaProgram,taaDepth,taaPreviousDepth,taaPhase,taaKey;
        boolean taaRequested=false,taaActive=false,taaValid=false,taaUnavailable=false,taaAdvanced=true;
        float taaYaw,taaPitch,taaJx,taaJy;
        long taaLastFrame;
        int hdrMode=0,cameraMode=0,volumeMode=0,glassMode=0;
        boolean photographicTone=true;
        boolean glassActive=false;
        boolean screenGiRequested=false,screenGiActive=false,screenGiUnavailable=false;
        int screenGiGatherProgram,screenGiCompositeProgram,screenGiGuide,screenGiGatherTex,screenGiGatherFbo,screenGiColor,screenGiColorFbo;
        int screenGiW,screenGiH,screenGiHistoryTex,screenGiHistoryFbo,screenGiSamples,screenGiKey,screenGiGeneration;
        long screenGiTime;
        int screenGiMeta,screenGiHistoryMeta,screenGiPhase;
        float screenGiYaw,screenGiPitch;
        boolean screenGiTracking;
        int volumeProgram,volumeTex,volumeFbo,volumeW,volumeH,volumeKey=-1;
        float volumeYaw,volumePitch;
        boolean volumeActive=false,volumeUnavailable=false;
        int exposureProgram,bloomProgram,exposureIndex,bloomW,bloomH;
        int photoMeterTex,photoMeterFbo,photoMeterSample=-1;
        boolean photoMeterUnavailable;
        int[] exposureTex=new int[2],exposureFbo=new int[2],bloomTex=new int[2],bloomFbo=new int[2];
        boolean exposureValid=false,cameraUnavailable=false,cameraAutoActive=false,cameraBloomActive=false;
        long cameraTime=0,bloomTime=0;
        int cameraReuseKey=-1;
        float cameraReuseYaw,cameraReusePitch,cameraReuseX,cameraReuseZ;
        boolean cameraReuseValid=false;
        int cameraReuseSkipped=0;
        void invalidateCameraReuse(){cameraReuseValid=false;}
        boolean aaHdr=false,hdrUnavailable=false;
        int ssrProgram,ssrDepth,ssrNormal,ssrResponse,ssrColor,ssrFbo;
        boolean ssrRequested=false,ssrActive=false,ssrUnavailable=false;
        boolean ssrHalf=true,ssrHalfActive=false,ssrHalfUnavailable=false;
        int ssrCompositeProgram,ssrHalfTex,ssrHalfFbo,ssrHalfW,ssrHalfH;
        final AdaptivePreview adaptivePreview=new AdaptivePreview();
        final AdaptiveEffects adaptiveEffects=new AdaptiveEffects();
        boolean autoEffects=false;
        final GpuFrameTimer gpuTimer=new GpuFrameTimer();
        final GpuStageProfiler stageProfiler=new GpuStageProfiler();
        final FrameStats frameStats=new FrameStats();
        final GpuFrameTimer photoTraceTimer=new GpuFrameTimer();
        long lastGameFrame=0;
        int aoKey=-1,aoMode=0;
        boolean horizonActive=false,cachedAoActive=false,cachedAoUnavailable=false;
        int aoGeometryProgram,aoCachedProgram,aoGeometryTex,aoCachedTex,aoCachedFbo;
        boolean aoGeometryAttached=false;
        int aoGeneration=0,aoCachedGeneration=-1;
        boolean softWindow=true,fastShadow=true;
        float aoYaw,aoPitch;
        int fabricMap,woodMap,roomMaps,fabricScan,woodScan,roomScan;
        boolean astcSupported=false;
        int astcMaps=0;long astcBytes=0,astcSaved=0;
        int refBase,refNormal,refOrm;
        boolean referenceFurniture=false;
        boolean hdFurniture=true;
        int query=0;
        boolean adaptive=true,queryPending=false,earlyDone=false;
        int cacheFbo=0,cacheY=0;
        int[] cacheTextures=new int[4];
        boolean fastCache=true,cacheReady=false,cacheUnavailable=false;
        int cacheWidth=0,cacheHeight=0;
        boolean moving=false;
        volatile boolean touchActive=false;
        PreviewMesh preview;
        int tileY=0;
        long lastPreviewReport=0;
        int previewFrames=0;
        double completedSeconds=0;
        boolean meshMode=true;
        int[] textures=new int[2],fbos=new int[2];
        boolean initialized=false,failed=false,paused=false,lamp=false,denoise=true;
        int denoiseMode=2;
        float yaw=-.18f,pitch=-.12f;
        float[] startPose;
        int projectView=0;
        boolean cutWalls(){
            if(projectScene!=null)projectScene.cut.clear();
            return planView()&&(!planWalls||(!topView()&&!planRoof&&projectScene!=null&&
                projectScene.coversTarget(eyeX(),eyeY(),eyeZ(),planTargetX,planTargetZ)));
        }
        float planYaw=.75f,planPitch=-.85f,planZoom=1f,interiorYaw=-.18f,interiorPitch=-.12f;
        float planTargetX=0,planTargetZ=0;
        boolean planRoof=false,planWalls=true,projectLamps=true,planTop=false;
        boolean suppliedTopPlan(){return projectScene!=null&&projectScene.topPlan!=null&&!elevationView();}
        boolean topView(){return planView()&&(planTop||suppliedTopPlan());}
        void toggleTop(){if(!planView()||suppliedTopPlan())return;planTop=!planTop;if(planTop){planRoof=false;planTargetX=planTargetZ=0;planZoom=1;}cameraTranslated();reset();}
        boolean planView(){return projectMode&&projectView==0;}
        void setProjectView(int selected){
            smoothLook(true);pendingPan=pendingTilt=0;lastLook=0;
            if(projectView!=0){interiorYaw=yaw;interiorPitch=pitch;}
            if(selected!=2&&projectMode&&nodeCount>0)dropPhotoMesh();
            projectView=selected;
            if(planView()){yaw=planYaw;pitch=planPitch;}else{yaw=interiorYaw;pitch=interiorPitch;}
            taaValid=false;screenGiSamples=0;exposureValid=false;cameraTranslated();
        }
        boolean elevationView(){return elevationMode&&projectScene!=null&&projectScene.elevation!=null;}
        void rotatePlan(float dx,float dy){
            if(topView()||elevationView()){float density=Math.max(1f,getResources().getDisplayMetrics().density);panPlan(dx*density,dy*density);return;}
            planYaw=(float)Math.IEEEremainder(planYaw+dx*.009,2*Math.PI);
            planPitch=Math.max(-1.48f,Math.min(-.20f,planPitch+dy*.009f));
            yaw=planYaw;pitch=planPitch;cameraTranslated();reset();
        }
        void zoomPlan(float scale){planZoom=Math.max(.012f,Math.min(3f,planZoom/scale));cameraTranslated();reset();}
        void panPlan(float dx,float dy){
            float units=(elevationView()?2f*elevationHalf():topView()?2f*topHalfHeight():1.26f*planDistance())/Math.max(1,screenH);
            if(elevationView()){float[] e=projectScene.elevation;planTargetX=Math.max(-e[4],Math.min(e[4],planTargetX-dx*units));planTargetZ=Math.max(-e[5],Math.min(e[5],planTargetZ+dy*units));cameraTranslated();reset();return;}
            float r=projectScene==null?2:projectScene.radius+1;
            if(topView()){planTargetX=Math.max(-r,Math.min(r,planTargetX-dx*units));planTargetZ=Math.max(-r,Math.min(r,planTargetZ-dy*units));cameraTranslated();reset();return;}
            planTargetX=Math.max(-r,Math.min(r,planTargetX-(float)Math.cos(yaw)*dx*units+(float)Math.sin(yaw)*dy*units));
            planTargetZ=Math.max(-r,Math.min(r,planTargetZ-(float)Math.sin(yaw)*dx*units-(float)Math.cos(yaw)*dy*units));
            cameraTranslated();reset();
        }
        void togglePlanRoof(){if(planView()){planRoof=!planRoof;cameraTranslated();reset();}}
        float planDistance(){
            float r=projectScene==null?2:projectScene.radius+projectScene.height*.5f;
            float aspect=Math.max(.2f,(float)screenW/Math.max(1,screenH));
            return Math.max(.22f,Math.min(75f,r*2.35f*planZoom*Math.max(1f,1f/aspect)));
        }
        float topHalfHeight(){
            if(suppliedTopPlan())return projectScene.topPlan[3]*.5f*planZoom;
            float aspect=Math.max(.1f,(float)screenW/Math.max(1,screenH));
            float width=projectScene==null?4:projectScene.planWidth,depth=projectScene==null?4:projectScene.planDepth;
            // Fit measured extents, rather than a perspective bounding sphere.
            // Allow wall thickness and a margin for the control dock.
            return Math.max(.11f,Math.max((width+.35f)/(2f*aspect*.80f),(depth+.35f)/(2f*.88f))*planZoom);
        }
        float elevationHalf(){float[] e=projectScene.elevation;float aspect=Math.max(.1f,(float)screenW/Math.max(1,screenH));return Math.max(.05f,Math.max(e[4]/(1.7f*aspect),e[5]/1.7f)*planZoom);}
        float eyeX(){if(elevationView()){float[] e=projectScene.elevation;return e[0]+e[2]*planTargetX+e[6]*e[8];}if(topView())return planTargetX+(suppliedTopPlan()?projectScene.topPlan[0]:0);return planView()?planTargetX+(float)(-Math.sin(yaw)*Math.cos(pitch)*planDistance()):walk.x;}
        float eyeY(){if(elevationView())return projectScene.elevation[5]*.5f+planTargetZ;if(topView())return (projectScene==null?3:projectScene.height)+5;return planView()?(projectScene==null?1:projectScene.height*.4f)-(float)Math.sin(pitch)*planDistance():WalkCamera.HEIGHT;}
        float eyeZ(){if(elevationView()){float[] e=projectScene.elevation;return e[1]+e[3]*planTargetX+e[7]*e[8];}if(topView())return planTargetZ+(suppliedTopPlan()?projectScene.topPlan[1]:0);return planView()?planTargetZ+(float)(Math.cos(yaw)*Math.cos(pitch)*planDistance()):walk.z;}
        final WalkCamera walk=new WalkCamera();
        int[] projectBody=new int[3],projectRoof=new int[3];
        int projectMaps,courtyard;
        private int courtyardTexture(){
            try(InputStream stream=getAssets().open("city.webp")){
                android.graphics.Bitmap image=android.graphics.BitmapFactory.decodeStream(stream);
                if(image==null)return 0;
                int[] ids=new int[1];
                try{
                    GLES30.glGenTextures(1,ids,0);
                    GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,ids[0]);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR_MIPMAP_LINEAR);
                    android.opengl.GLUtils.texImage2D(GLES30.GL_TEXTURE_2D,0,image,0);
                    GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D);
                    if(GLES30.glGetError()==0)return ids[0];
                    GLES30.glDeleteTextures(1,ids,0);return 0;
                }finally{image.recycle();GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,0);}
            }catch(Exception e){android.util.Log.w("ZAMER_PT","Courtyard unavailable",e);return 0;}
        }
        private void exterior(int p,int unit){
            if(!projectMode)return;
            bindUnit(p,"courtyard",courtyard,unit);
            GLES30.glUniform1i(loc(p,"courtyardReady"),courtyard!=0?1:0);
        }
        ProjectSceneAdapter projectScene;
        volatile boolean projectPhotoAvailable;
        int projectShadowProgram,projectShadowTiles;
        boolean projectShadowFailed;
        boolean walkEnabled=false,walkFxAuto=true;
        final WalkRenderBudget walkBudget=new WalkRenderBudget();
        boolean walkReduced=false;
        float walkForward,walkSide;
        long walkTime;
        float walkVelocityForward,walkVelocitySide;
        float taaEyeX=.65f,taaEyeZ=1.77f,giEyeX=.65f,giEyeZ=1.77f;
        private float cameraTanHalf(){
            return projectMode && projectView==1 ? WalkCamera.lens((float)screenW/Math.max(1,screenH)) : .63f;
        }
        private void eyeUniform(int program){
            GLES30.glUniform1f(loc(program,"cameraTanHalf"),cameraTanHalf());
            GLES30.glUniform3f(loc(program,"cameraEye"),eyeX(),eyeY(),eyeZ());
            GLES30.glUniform1i(loc(program,"projectMode"),projectMode?1:0);
            GLES30.glUniform1i(loc(program,"projectPlanView"),planView()?1:0);
            GLES30.glUniform1i(loc(program,"projectTopView"),topView()?1:0);
            GLES30.glUniform1i(loc(program,"projectElevationView"),elevationView()?1:0);
            if(elevationView()){
                float[] e=projectScene.elevation;
                GLES30.glUniform4f(loc(program,"elevationFrame"),e[0],e[1],e[2],e[3]);
                GLES30.glUniform4f(loc(program,"elevationBounds"),e[4],e[5],e[6],e[7]);
                GLES30.glUniform1f(loc(program,"elevationDepth"),e[8]+e[9]);
            }
            GLES30.glUniform1f(loc(program,"projectOrthoHalf"),elevationView()?elevationHalf():topView()?topHalfHeight():.63f*planDistance());
            GLES30.glUniform1i(loc(program,"projectTexturesReady"),projectMaps!=0?1:0);
            GLES30.glUniform1i(loc(program,"projectNormalReady"),projectMode&&refNormal!=0?1:0);
            GLES30.glUniform1i(loc(program,"projectOrmReady"),projectMode&&refOrm!=0?1:0);
        }
        void homeCamera(){
            if(planView()){planYaw=.75f;planPitch=-.85f;planZoom=1;planTargetX=planTargetZ=0;planRoof=false;planWalls=true;yaw=planYaw;pitch=planPitch;cameraTranslated();reset();return;}
            pendingPan=pendingTilt=0;lastLook=0;walk.home();yaw=walk.openHeading();if(startPose!=null){walk.x=startPose[0];walk.z=startPose[1];yaw=startPose[2];}pitch=-.12f;stopWalk();walkBudget.reset();
            taaValid=false;screenGiSamples=0;cameraTranslated();reset();
        }
        private void cameraTranslated(){
            aoKey=-1;volumeKey=-1;fullReady=false;cacheReady=false;hybridReady=false;cacheY=0;
            aaSamples=aaPhase=0;
        }
        private void stopWalk(){
            walkForward=walkSide=walkVelocityForward=walkVelocitySide=0;walkTime=0;
        }
        private void tickWalk(){
            if(!walkEnabled||mode!=1){stopWalk();return;}
            long now=System.nanoTime();
            float dt=walkTime==0?1f/60f:Math.min(.10f,(now-walkTime)*1e-9f);
            walkTime=now;
            // Frame-rate independent acceleration/deceleration.
            walkVelocityForward=WalkCamera.approach(walkVelocityForward,walkForward,dt);
            walkVelocitySide=WalkCamera.approach(walkVelocitySide,walkSide,dt);
            if(walk.move(yaw,walkVelocityForward,walkVelocitySide,dt))cameraTranslated();
        }
        String gpu="";
        int softwarePlanProgram;
        long start;
        // Pure configuration: safe to apply before the GL context exists.
        void configureTestPreset(TestPreset p){
            mode=1;meshMode=true;hdFurniture=true;referenceFurniture=false;
            gameMaterials=18;previewQuality=p.resolution;taaRequested=true;taaAdvanced=true;hdrMode=1;
            cameraMode=p.camera;glassMode=p.glass;volumeMode=p.volume;photographicTone=true;
            softWindow=p.soft;fastShadow=true;aoMode=p.ao;
            screenGiRequested=p.ssgi;ssrRequested=p.ssr;ssrHalf=true;
            photoEnvironment=true;giVisibilityRequested=p.visibleGi;
            autoEffects=p.auto;gameUpscale=p.upscale;
            walkFxAuto=p.walkAuto;stopWalk();walkBudget.reset();walkReduced=false;
            taaValid=false;taaPhase=0;screenGiSamples=0;
            exposureValid=false;cameraTime=0;volumeKey=-1;
            adaptivePreview.resetAt(previewQuality==4?3:2);adaptiveEffects.reset();stageProfiler.invalidate();frameStats.reset();lastGameFrame=lastPreviewReport=0;previewFrames=0;
        }
        @Override public void onSurfaceCreated(GL10 unused,EGLConfig config){
            mirrorTexture=mirrorFbo=mirrorDepth=0;
            failed=false;initialized=false;screenW=0;screenH=0;textures=new int[2];fbos=new int[2];
            // A recreated context cannot reuse any old motion history or optional program ID.
            stopWalk();walkBudget.reset();walkReduced=false;lastPreviewReport=0;previewFrames=0;
            invalidateCameraReuse();bloomTime=0;
            skyProgram=0;
            guideFbo=0;guideZ=0;guideW=0;guideH=0;fullGuide=new int[4];fullReady=false;
            cacheFbo=0;cacheDepthBuffer=0;cacheTextures=new int[4];cacheUnavailable=false;cacheReady=false;cacheWidth=0;cacheHeight=0;
            query=0;queryPending=false;earlyDone=false;
            gameUpInput=gameUpInputFbo=gameUpOutput=gameUpOutputFbo=0;gameUpActive=gameUpUnavailable=false;
            gameRcasStops=1.25f;gameRcasTime=0L;
            aaW=aaH=aaDepth=aaCurrent=aaSamples=aaPhase=aaTargetCount=0;aaTextures=new int[3];aaFbos=new int[3];aaUnavailable=aaActive=false;aaHdr=hdrUnavailable=false;
            ssrDepth=ssrNormal=ssrResponse=ssrColor=ssrFbo=ssrProgram=0;ssrActive=ssrUnavailable=false;
            ssrCompositeProgram=ssrHalfTex=ssrHalfFbo=ssrHalfW=ssrHalfH=0;ssrHalfActive=ssrHalfUnavailable=false;
            exposureTex=new int[2];exposureFbo=new int[2];bloomTex=new int[2];bloomFbo=new int[2];
            photoMeterTex=photoMeterFbo=0;photoMeterSample=-1;photoMeterUnavailable=false;
            exposureProgram=bloomProgram=exposureIndex=bloomW=bloomH=0;exposureValid=cameraUnavailable=cameraAutoActive=cameraBloomActive=false;cameraTime=0;
            try{
                gpu=GLES30.glGetString(GLES30.GL_RENDERER);
                astcSupported=false;astcMaps=0;astcBytes=astcSaved=0;
                int[] extCount=new int[1];
                GLES30.glGetIntegerv(GLES30.GL_NUM_EXTENSIONS,extCount,0);
                for(int i=0;i<extCount[0];i++){
                    String ext=GLES30.glGetStringi(GLES30.GL_EXTENSIONS,i);
                    if("GL_KHR_texture_compression_astc_ldr".equals(ext)||"GL_KHR_texture_compression_astc_hdr".equals(ext))astcSupported=true;
                }
                gpuTimer.init();stageProfiler.init();frameStats.reset();photoTraceTimer.init();adaptivePreview.resetAt(previewQuality==4?3:2);adaptiveEffects.reset();lastGameFrame=0;aoKey=-1;
                report("GPU: "+gpu+" · компиляция шейдеров");
                String source=asset("trace.frag");
                trace=program(vertex,source);display=program(vertex,asset("display.frag"));
                fsrInput=fsrInputFbo=fsrOutput=fsrOutputFbo=0;
                try{fsrEasu=program(vertex,fsrSource("fsr_easu.frag"));fsrRcas=program(vertex,fsrSource("fsr_rcas.frag"));}catch(Exception e){fsrEasu=fsrRcas=0;android.util.Log.w("ZAMER_PT","FSR unavailable",e);}
                try{
                    primaryProgram=program(vertex,source.replace("#version 300 es\n","#version 300 es\n#define PRIMARY_PASS 1\n"));
                }catch(Exception e){
                    primaryProgram=0;android.util.Log.w("ZAMER_PT","Primary cache unavailable",e);
                }
                try{
                    convergeProgram=program(vertex,asset("converge.frag"));
                }catch(Exception e){
                    convergeProgram=0;android.util.Log.w("ZAMER_PT","Convergence probe unavailable",e);
                }
                // Let mobile drivers fold out the standalone demo BRDF and its samplers.
                String liveFragment=asset("preview.frag");
                if(projectMode)liveFragment=liveFragment.replace("uniform int projectMode,", "const int projectMode=1; uniform int ");
                previewProgram=program(asset("preview.vert"),liveFragment);
                String driver=String.valueOf(gpu).toLowerCase(java.util.Locale.ROOT);
                softwarePlanProgram=0;
                if(projectMode && (driver.contains("swiftshader")||driver.contains("llvmpipe")||driver.contains("softpipe")
                        ||"ranchu".equals(android.os.Build.HARDWARE)||"goldfish".equals(android.os.Build.HARDWARE))){
                    softwarePlanProgram=program(asset("preview.vert"),asset("preview.frag").replace("#version 300 es\n","#version 300 es\n#define PLAN_EDITOR 1\n"));
                }
                try{ssrProgram=program(vertex,asset("ssr.frag"));}
                catch(Exception e){ssrUnavailable=true;android.util.Log.w("ZAMER_PT","SSR shader fallback",e);}
                try{
                    exposureProgram=program(vertex,asset(projectMode?"project_meter.frag":"camera_exposure.frag"));
                    bloomProgram=program(vertex,asset("camera_bloom.frag"));
                }catch(Exception e){cameraUnavailable=true;android.util.Log.w("ZAMER_PT","Camera effects unavailable",e);}
                taaProgram=taaDepth=taaPreviousDepth=taaPhase=0;
                taaValid=taaActive=taaUnavailable=false;taaLastFrame=0;
                try{taaProgram=program(vertex,asset("taa_reproject.frag"));}
                catch(Exception e){taaUnavailable=true;android.util.Log.w("ZAMER_PT","TAA unavailable",e);}
                volumeProgram=volumeTex=volumeFbo=volumeW=volumeH=0;volumeKey=-1;
                volumeActive=volumeUnavailable=false;
                try{volumeProgram=program(vertex,asset("volume_light.frag"));}
                catch(Exception e){volumeUnavailable=true;android.util.Log.w("ZAMER_PT","Volume unavailable",e);}
                try{ssrCompositeProgram=program(vertex,asset("ssr_composite.frag"));}
                catch(Exception e){ssrHalfUnavailable=true;android.util.Log.w("ZAMER_PT","Half SSR unavailable",e);}
                screenGiGatherProgram=screenGiCompositeProgram=screenGiGuide=screenGiGatherTex=screenGiGatherFbo=screenGiColor=screenGiColorFbo=screenGiW=screenGiH=0;
                screenGiHistoryTex=screenGiHistoryFbo=screenGiSamples=screenGiMeta=screenGiHistoryMeta=screenGiPhase=0;screenGiTime=0;screenGiTracking=false;
                screenGiActive=screenGiUnavailable=false;
                try{screenGiGatherProgram=program(vertex,asset("ssgi_gather.frag"));screenGiCompositeProgram=program(vertex,asset("ssgi_composite.frag"));}
                catch(Exception e){screenGiUnavailable=true;android.util.Log.w("ZAMER_PT","SSGI unavailable",e);}
                aaResolveProgram=aaPresentProgram=0;
                try{
                    aaResolveProgram=program(vertex,asset("temporal_resolve.frag"));
                    aaPresentProgram=program(vertex,asset("preview_present.frag"));
                }catch(Exception e){
                    aaUnavailable=true;android.util.Log.w("ZAMER_PT","Preview AA unavailable",e);
                }
                fabricMap=woodMap=fabricScan=woodScan=0;
                if(!projectMode){
                try{
                    fabricMap=loadMaterialMap("fabric_pbr.rgba");
                    woodMap=loadMaterialMap("wood_pbr.rgba");
                }catch(Exception e){
                    GLES30.glDeleteTextures(2,new int[]{fabricMap,woodMap},0);
                    fabricMap=woodMap=0;
                    android.util.Log.w("ZAMER_PT","P12 maps unavailable; P9 fallback",e);
                }
                fabricScan=woodScan=0;
                try{
                    fabricScan=loadMaterialMap("fabric_scan.rgba");
                    woodScan=loadMaterialMap("wood_scan.rgba");
                }catch(Exception e){
                    GLES30.glDeleteTextures(2,new int[]{fabricScan,woodScan},0);
                    fabricScan=woodScan=0;
                    android.util.Log.w("ZAMER_PT","Scanned materials unavailable",e);
                }
                }
                roomMaps=0;
                try{roomMaps=loadTextureArray("room_finishes.rgba",3,GLES30.GL_RGBA8,512);}
                catch(Exception e){android.util.Log.w("ZAMER_PT","Room finishes unavailable; P17 fallback",e);}
                roomScan=0;
                try{roomScan=loadTextureArray("room_scan.rgba",3,GLES30.GL_RGBA8,512);}
                catch(Exception e){android.util.Log.w("ZAMER_PT","Scanned room unavailable",e);}
                aoProgram=aoFbo=aoTex=aoW=aoH=0;
                aoGeometryProgram=aoCachedProgram=aoGeometryTex=aoCachedTex=aoCachedFbo=0;
                aoGeometryAttached=cachedAoActive=cachedAoUnavailable=false;aoGeneration=0;aoCachedGeneration=-1;
                try{aoGeometryProgram=program(asset("preview.vert"),asset("ao_geometry.frag"));aoCachedProgram=program(vertex,asset("ao_cached.frag"));}
                catch(Exception e){cachedAoUnavailable=true;android.util.Log.w("ZAMER_PT","Cached AO unavailable",e);}
                try{aoProgram=program(asset("preview.vert"),"#version 300 es\nprecision highp float; void main(){}");}catch(Exception e){aoProgram=0;}
                shadowProgram=shadowFbo=shadowTex=lampShadowProgram=0;shadowMesh=lampShadowKey=-1;
                projectShadowProgram=projectShadowTiles=0;projectShadowFailed=false;
                if(!projectMode){
                try{
                    shadowProgram=program("#version 300 es\nlayout(location=0) in vec3 position; uniform vec3 lightOrigin; void main(){vec3 d=position-lightOrigin;gl_Position=vec4(d.x/3.,d.y/2.,1.004008*d.z-.02004008,d.z);}", "#version 300 es\nprecision highp float; void main(){}");
                    int[] ids=new int[1];GLES30.glGenTextures(1,ids,0);shadowTex=ids[0];
                    GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,shadowTex);
                    GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_DEPTH_COMPONENT24,1024,1024,0,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT,null);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                    GLES30.glGenFramebuffers(1,ids,0);shadowFbo=ids[0];
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowFbo);
                    GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_TEXTURE_2D,shadowTex,0);
                    GLES30.glDrawBuffers(1,new int[]{GLES30.GL_NONE},0);GLES30.glReadBuffer(GLES30.GL_NONE);
                    if(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)!=GLES30.GL_FRAMEBUFFER_COMPLETE)shadowProgram=0;
                }catch(Exception e){shadowProgram=0;}
                finally{GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);}
                if(shadowProgram!=0)try{
                    lampShadowProgram=program("#version 300 es\nlayout(location=0) in vec3 position; void main(){vec3 d=position-vec3(0,2.60,0);float z=-d.y;gl_Position=vec4(d.x/3.,d.z/3.,1.004008*z-.02004008,z);}", "#version 300 es\nprecision highp float; void main(){}");
                }catch(Exception e){lampShadowProgram=0;android.util.Log.w("ZAMER_PT","Lamp shadow fallback",e);}
                shadowAtlasTex=shadowAtlasFbo=0;atlasMesh=-1;skyProgram=0;
                try{skyProgram=program(asset("sky.vert"),asset("sky.frag"));}catch(Exception e){android.util.Log.w("ZAMER_PT","Sky unavailable",e);}
                if(shadowProgram!=0)try{initShadowAtlas();}catch(Exception e){android.util.Log.w("ZAMER_PT","Shadow atlas unavailable",e);}
                }else{shadowAtlasTex=shadowAtlasFbo=0;atlasMesh=-1;skyProgram=0;}
                try{upscaleProgram=program(vertex,asset("hybrid_upscale.frag"));}catch(Exception e){upscaleProgram=0;}
                try{hybridProgram=program(asset("preview.vert"),asset("hybrid_gbuffer.frag"));}catch(Exception e){hybridProgram=0;android.util.Log.w("ZAMER_PT","Hybrid unavailable",e);}
                report("GPU: "+gpu+" · загрузка BVH");
                projectMaps=0;
                if(projectMode){
                    projectPhotoAvailable=false;
                    try{loadProject();}catch(OutOfMemoryError e){
                        throw new IllegalStateException("Недостаточно памяти для загрузки 3D-проекта",e);
                    }
                    shadowProgram=lampShadowProgram=0;skyProgram=0;
                    initProjectShadows();
                    GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
                    courtyard=courtyardTexture();
                    try{skyProgram=program(asset("sky.vert"),asset("project_sky.frag"));}
                    catch(Exception error){android.util.Log.w("ZAMER_PT","Sky fallback",error);}
                    giVolume=giVisibilityTex=combinedGi=photoCombinedGi=reflectionTex=photoGi=photoReflection=environmentTex=0;
                    giVisibilityActive=combinedGiActive=false;mergedReflection=0;reflectionCombinedMode=0;
                }else{
                loadMesh();
                loadReference();
                giVolume=loadGiVolume("");giVisibilityTex=loadGiVisibility();giVisibilityActive=false;
                combinedGi=loadGiVolume("combined_");photoCombinedGi=loadGiVolume("photo_combined_");combinedGiActive=false;
                reflectionTex=loadReflectionProbes("");
                mergedReflection=0;mergedReflectionEnvironment=-1;mergedReflectionFailedMask=0;reflectionCombinedMode=0;
                loadEnvironment();
                }
                initialized=true;
            }catch(Exception e){fail(e);}
        }
        private int switchIndex;
        private void tip(String text){
            runOnUiThread(()->android.widget.Toast.makeText(MainActivity.this,text,android.widget.Toast.LENGTH_SHORT).show());
        }
        void nextSwitch(){
            if(projectScene==null||projectView!=1)return;
            java.util.ArrayList<WalkActions.Key> list=projectScene.actions.keys;
            for(int i=0;i<list.size();i++){
                WalkActions.Key k=list.get(switchIndex++%list.size());
                for(float step:new float[]{.58f,.39f,.8f,.3f}){
                    float x=k.x+k.nx*step,z=k.z+k.nz*step;
                    if(!projectScene.clear(x,z))continue;
                    stopWalk();walk.x=x;walk.z=z;pendingPan=pendingTilt=0;lastLook=0;
                    yaw=(float)Math.atan2(-k.nx,k.nz);
                    pitch=(float)Math.atan2(k.y-WalkCamera.HEIGHT,step);
                    cameraTranslated();reset();
                    tip(k.name.isEmpty()?"Нажми на клавишу":k.name+" · нажми на клавишу");
                    return;
                }
            }
            tip(list.isEmpty()?"Добавь настенный выключатель в электрике":"Нет свободного места перед выключателем");
        }
        void syncLights(){
            projectLamps=projectScene.actions.visible>0;
            screenGiSamples=0;taaValid=false;exposureValid=false;volumeKey=-1;reset();
            boolean on=projectLamps,led=projectScene.actions.strip;
            runOnUiThread(()->{if(projectChrome!=null){projectChrome.lightState(on);projectChrome.stripState(led);}});
        }
        void tapWalk(float u,float v){
            if(projectScene==null||projectView!=1)return;
            String answer=projectScene.tap(new WalkActions.Ray(eyeX(),eyeY(),eyeZ(),yaw,pitch,(float)screenW/Math.max(screenH,1),u,v,cameraTanHalf()));
            if(answer==null)return;
            if(!answer.isEmpty()){
                syncLights();tip(answer);
                android.util.Log.i("ZamerPlan","Walk key active="+projectScene.actions.visible);
            }
            else{taaValid=false;screenGiSamples=0;reset();}
        }
        private void projectLights(int p){
            if(!projectMode||projectScene==null)return;
            GLES30.glUniform1i(loc(p,"projectWindowCount"),projectScene.windowCount);
            GLES30.glUniform4fv(loc(p,"projectWindowCenter[0]"),projectScene.windowCount,projectScene.windowCenter,0);
            GLES30.glUniform4fv(loc(p,"projectWindowAxis[0]"),projectScene.windowCount,projectScene.windowAxis,0);
            WalkActions controls=projectScene.actions;
            int lamps=projectLamps?controls.visible:0;
            float warmth=Math.max(0,Math.min(1,(6500-controls.kelvin)/4300f));
            float energy=controls.intensity;
            GLES30.glUniform3f(loc(p,"lampTint"),energy,energy*(1-.35f*warmth),energy*(1-.69f*warmth));
            if(p==previewProgram){
                int n=lamps==0?0:controls.shadows(walkReduced?6:14);
                GLES30.glUniform1i(loc(p,"blockerCount"),n);
                if(n>0){
                    GLES30.glUniform4fv(loc(p,"shadowBox[0]"),n,controls.blocker,0);
                    GLES30.glUniform4fv(loc(p,"shadowAxes[0]"),n,controls.axes,0);
                }
            }
            GLES30.glUniform1i(loc(p,"projectLampCount"),lamps);
            if(p==previewProgram){
                int walls=lamps==0?0:projectScene.occluderCount;
                GLES30.glUniform1i(loc(p,"occluderCount"),walls);
                if(walls>0){
                    GLES30.glUniform4fv(loc(p,"occluder[0]"),walls,projectScene.occluder,0);
                    GLES30.glUniform2fv(loc(p,"heights[0]"),walls,projectScene.heights,0);
                }
            }
            if(lamps>0){GLES30.glUniform4fv(loc(p,"projectLampPosition[0]"),lamps,projectScene.actions.positions,0);GLES30.glUniform4fv(loc(p,"projectLampDirection[0]"),lamps,projectScene.actions.directions,0);}
        }
        // One planar reflection per frame, shared by coplanar mirrors.
        private int mirrorTexture,mirrorFbo,mirrorDepth;
        private static final int MIRROR_SIDE=480;
        private boolean mirrorTarget(){
            if(mirrorFbo!=0)return mirrorFbo>0;
            int[] id=new int[1];
            GLES30.glGenTextures(1,id,0);mirrorTexture=id[0];
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,mirrorTexture);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGBA8,MIRROR_SIDE,MIRROR_SIDE,0,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE,null);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,0);
            GLES30.glGenRenderbuffers(1,id,0);mirrorDepth=id[0];
            GLES30.glBindRenderbuffer(GLES30.GL_RENDERBUFFER,mirrorDepth);
            GLES30.glRenderbufferStorage(GLES30.GL_RENDERBUFFER,GLES30.GL_DEPTH_COMPONENT16,MIRROR_SIDE,MIRROR_SIDE);
            GLES30.glBindRenderbuffer(GLES30.GL_RENDERBUFFER,0);
            GLES30.glGenFramebuffers(1,id,0);mirrorFbo=id[0];
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,mirrorFbo);
            GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,mirrorTexture,0);
            GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_RENDERBUFFER,mirrorDepth);
            if(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)==GLES30.GL_FRAMEBUFFER_COMPLETE)return true;
            GLES30.glDeleteFramebuffers(1,new int[]{mirrorFbo},0);
            GLES30.glDeleteTextures(1,new int[]{mirrorTexture},0);
            GLES30.glDeleteRenderbuffers(1,new int[]{mirrorDepth},0);
            mirrorFbo=-1;return false;
        }
        private void drawMirror(int w,int h,float jx,float jy,boolean aoReady){
            int p=previewProgram;
            bindUnit(p,"planarMap",0,1);
            GLES30.glUniform1i(loc(p,"mirrorMode"),0);
            if(!projectMode||projectScene==null||planView()||projectScene.actions.mirrors.isEmpty())return;
            float ex=eyeX(),ez=eyeZ(),fx=(float)Math.sin(yaw),fz=-(float)Math.cos(yaw);
            float[] m=null;float best=Float.MAX_VALUE,d=0;
            FrustumCull camera=new FrustumCull(ex,eyeY(),ez,yaw,pitch,(float)screenW/screenH,jx,jy,cameraTanHalf());
            for(float[] item:projectScene.actions.mirrors){
                if(projectScene.mirrorHidden(item,camera,ex,eyeY(),ez))continue;
                float x=ex-item[0],z=ez-item[2],dist=x*item[3]+z*item[4],r=x*x+z*z;
                float forward=-x*fx-z*fz;
                if(dist<.012f||forward<-.5f*item[5]||r>=best)continue;
                if(Math.abs(x*fz-z*fx)>Math.max(0,forward)*.85f*w/h+item[5]*.76f)continue;
                m=item;best=r;d=dist;
            }
            if(m==null)return;
            if(!mirrorTarget()){
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaActive?aaFbos[0]:0);return;
            }
            float along=fx*m[3]+fz*m[4];
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,mirrorFbo);
            int side=MIRROR_SIDE;
            GLES30.glViewport(0,0,side,side);
            GLES30.glClearColor(.67f,.75f,.84f,1);
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT|GLES30.GL_DEPTH_BUFFER_BIT);
            GLES30.glUniform4f(loc(p,"mirrorPlane"),m[0],m[2],m[3],m[4]);
            GLES30.glUniform1i(loc(p,"mirrorMode"),1);
            GLES30.glUniform3f(loc(p,"cameraEye"),ex-2*d*m[3],eyeY(),ez-2*d*m[4]);
            GLES30.glUniform1f(loc(p,"yaw"),(float)Math.atan2(fx-2*along*m[3],-fz+2*along*m[4]));
            GLES30.glUniform2f(loc(p,"jitterNdc"),0,0);
            GLES30.glUniform1i(loc(p,"ssrOutput"),0);GLES30.glUniform1i(loc(p,"giOutput"),0);
            GLES30.glUniform1i(loc(p,"aoEnabled"),0);GLES30.glUniform1i(loc(p,"linearHDR"),0);
            float reflectedYaw=(float)Math.atan2(fx-2*along*m[3],-fz+2*along*m[4]);
            projectScene.submit(projectBody,new FrustumCull(ex-2*d*m[3],eyeY(),ez-2*d*m[4],reflectedYaw,pitch,
                (float)screenW/screenH,0,0,cameraTanHalf()),0,0,0,false);
            ProjectSceneAdapter.draw(projectRoof);GLES30.glBindVertexArray(0);
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaActive?aaFbos[0]:0);
            GLES30.glViewport(0,0,w,h);
            eyeUniform(p);GLES30.glUniform1f(loc(p,"yaw"),yaw);
            GLES30.glUniform2f(loc(p,"jitterNdc"),jx,jy);
            GLES30.glUniform1i(loc(p,"ssrOutput"),ssrActive?1:0);
            GLES30.glUniform1i(loc(p,"giOutput"),screenGiActive?1:0);
            GLES30.glUniform1i(loc(p,"aoEnabled"),aoReady?1:0);
            GLES30.glUniform1i(loc(p,"linearHDR"),aaActive&&aaHdr?1:0);
            bindUnit(p,"planarMap",mirrorTexture,1);GLES30.glUniform1i(loc(p,"mirrorMode"),2);
        }
        private int packedPose;
        private void dropPhotoMesh(){
            GLES30.glDeleteTextures(2,new int[]{bvhTexture,triangleTexture},0);
            bvhTexture=triangleTexture=nodeCount=0;packedPose=-1;
        }
        private void photoRows(boolean tree,int total,int offset,int rows,ByteBuffer data){
            if(offset==0){
                int[] id=new int[1];
                GLES30.glGenTextures(1,id,0);
                if(tree)bvhTexture=id[0];else triangleTexture=id[0];
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,id[0]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexStorage2D(GLES30.GL_TEXTURE_2D,1,GLES30.GL_RGBA32F,dataWidth,total);
            }
            GLES30.glTexSubImage2D(GLES30.GL_TEXTURE_2D,0,0,offset,dataWidth,rows,GLES30.GL_RGBA,GLES30.GL_FLOAT,data.asFloatBuffer());
            int err=GLES30.glGetError();
            if(err!=0)throw new IllegalStateException("Photo geometry GL "+err);
        }
        boolean preparePose(){
            if(!projectMode||projectScene==null)return false;
            WalkActions a=projectScene.actions;
            a.tick(projectBody[1],System.nanoTime(),false);
            if(a.pose==packedPose&&nodeCount>0)return true;
            try{
                GLES30.glGetError();
                dropPhotoMesh();
                GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
                ProjectSceneAdapter.Packed p=projectScene.repack(projectBody,projectRoof,this::photoRows);
                nodeCount=p.nodeCount;packedPose=a.pose;
                invalidateCameraReuse();
                return true;
            }catch(RuntimeException|OutOfMemoryError ex){
                dropPhotoMesh();
                android.util.Log.w("ZAMER_PT","Photo pose failed",ex);return false;
            }
        }
        private void loadProject()throws Exception{
            java.io.File file=new java.io.File(getCacheDir(),"zamer-project-scene-v1.json");
            if(file.length()<=0||file.length()>2*1024*1024)throw new IllegalArgumentException("Project snapshot size");
            byte[] raw;try(java.io.FileInputStream in=new java.io.FileInputStream(file)){raw=in.readAllBytes();}
            projectScene=null;walk.navigation=null;
            ProjectSceneAdapter scene=new ProjectSceneAdapter(new org.json.JSONObject(new String(raw,StandardCharsets.UTF_8)),getAssets(),getCacheDir(),true);
            projectScene=scene;
            projectLamps=scene.actions.visible>0;
            runOnUiThread(()->{if(projectChrome!=null)projectChrome.lightState(projectLamps);});
            projectBody=scene.upload(scene.body,scene.bodyCount);projectRoof=scene.upload(scene.roof,scene.roofCount);
            projectMaps=scene.textures.upload();refBase=projectMaps;
            refNormal=scene.textures.uploadNormals();refOrm=scene.textures.uploadOrm();
            scene.textures.releasePixels();
            dataWidth=1024;triangleCount=scene.triangles;
            nodeCount=bvhTexture=triangleTexture=0;
            int[] cap=new int[1];GLES30.glGetIntegerv(GLES30.GL_MAX_TEXTURE_SIZE,cap,0);
            // The plan and walk shaders never sample the photo BVH.
            // Read the current GPU pose only when the user requests a photo.
            projectPhotoAvailable=scene.fitsPhoto(cap[0]);
            mode=1;packedPose=-1;
            long cpuGeometryBytes=scene.releaseCpuGeometry();
            android.util.Log.i("ZAMER_PT","Released project CPU geometry references: "+cpuGeometryBytes+" bytes");
            hdNodeCount=hdBvhTexture=hdTriangleTexture=0;
            preview=new PreviewMesh();walk.navigation=scene;walk.home();
            planTargetX=scene.orbitX;planTargetZ=scene.orbitZ;
            interiorYaw=walk.openHeading();interiorPitch=-.12f;
            if(planView()){yaw=planYaw;pitch=planPitch;}else{yaw=interiorYaw;pitch=interiorPitch;}
            report("P91 · проект · "+triangleCount+" tri · "+nodeCount+" BVH");
        }
        private void loadMesh() throws Exception {
            byte[] raw;
            try(InputStream s=getAssets().open("scene.mesh")){raw=s.readAllBytes();}
            ByteBuffer b=ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN);
            if(b.remaining()<16||b.getInt()!=0x3354505a)throw new IllegalStateException("Неверный формат ZPT3");
            dataWidth=b.getInt();nodeCount=b.getInt();triangleCount=b.getInt();
            int[] cap=new int[1];GLES30.glGetIntegerv(GLES30.GL_MAX_TEXTURE_SIZE,cap,0);
            if(dataWidth!=1024||dataWidth>cap[0]||nodeCount<1||nodeCount>200000||triangleCount<1||triangleCount>100000)
                throw new IllegalStateException("Недопустимый размер BVH");
            int bh=(nodeCount*2+dataWidth-1)/dataWidth,th=(triangleCount*7+dataWidth-1)/dataWidth;
            if(bh>cap[0]||th>cap[0]||b.remaining()!=(bh+th)*dataWidth*16)
                throw new IllegalStateException("Поврежденные данные BVH");
            bvhTexture=uploadData(b,bh);
            ByteBuffer rasterData=b.slice().order(ByteOrder.LITTLE_ENDIAN);
            triangleTexture=uploadData(b,th);
            preview=new PreviewMesh();preview.load(rasterData,triangleCount);
            preview.loadRoomDetails(asset("room_details.csv"));
            hdNodeCount=hdBvhTexture=hdTriangleTexture=0;
            try(InputStream s=getAssets().open("scene_hd.mesh")){
                ByteBuffer hd=ByteBuffer.wrap(s.readAllBytes()).order(ByteOrder.LITTLE_ENDIAN);
                if(hd.remaining()<16||hd.getInt()!=0x3354505a||hd.getInt()!=dataWidth)throw new IllegalStateException("HD magic");
                int nodes=hd.getInt(),tris=hd.getInt();
                if(nodes<1||nodes>50000||tris<1||tris>34000)throw new IllegalStateException("HD count");
                int bRows=(nodes*2+dataWidth-1)/dataWidth,tRows=(tris*7+dataWidth-1)/dataWidth;
                if(bRows>cap[0]||tRows>cap[0]||hd.remaining()!=(bRows+tRows)*dataWidth*16)throw new IllegalStateException("HD size");
                hdBvhTexture=uploadData(hd,bRows);
                ByteBuffer hdRaster=hd.slice().order(ByteOrder.LITTLE_ENDIAN);
                hdTriangleTexture=uploadData(hd,tRows);
                preview.loadHd(hdRaster,tris);
                hdNodeCount=nodes;
            }catch(Exception e){
                GLES30.glDeleteTextures(2,new int[]{hdBvhTexture,hdTriangleTexture},0);
                hdNodeCount=hdBvhTexture=hdTriangleTexture=0;
                android.util.Log.w("ZAMER_PT","HD furniture unavailable",e);
            }
            report("GLB: "+triangleCount+" треуг. · "+nodeCount+" BVH");
        }
        private void loadReference(){
            refBase=refNormal=refOrm=0;
            try(InputStream s=getAssets().open("reference.mesh")){
                ByteBuffer b=ByteBuffer.wrap(s.readAllBytes()).order(ByteOrder.LITTLE_ENDIAN);
                if(b.remaining()<12||b.getInt()!=0x3146525a)throw new IllegalStateException("REF magic");
                int tris=b.getInt(),layers=b.getInt();
                if(tris<1||tris>100000||layers<1||layers>8||b.remaining()!=tris*3*13*4)throw new IllegalStateException("REF size");
                refBase=loadReferenceMap("reference_base.rgba",layers,GLES30.GL_SRGB8_ALPHA8);
                refNormal=loadReferenceMap("reference_normal.rgba",layers,GLES30.GL_RGBA8);
                refOrm=loadReferenceMap("reference_orm.rgba",layers,GLES30.GL_RGBA8);
                preview.loadReference(b.slice().order(ByteOrder.LITTLE_ENDIAN),tris);
            }catch(Exception e){
                GLES30.glDeleteTextures(3,new int[]{refBase,refNormal,refOrm},0);
                refBase=refNormal=refOrm=0;
                android.util.Log.w("ZAMER_PT","Reference unavailable",e);
            }
        }
        private int loadReferenceMap(String name,int layers,int format)throws Exception{
            return loadTextureArray(name,layers,format,1024);
        }
        private int loadTextureArray(String name,int layers,int format,int n)throws Exception{
            // Reference GLB maps remain untouched in P38.
            if(name.equals("room_finishes.rgba")||name.equals("room_scan.rgba")){
                int compressed=tryAstc(name,n,layers,true);
                if(compressed!=0)return compressed;
            }
            byte[] raw;try(InputStream s=getAssets().open(name)){raw=s.readAllBytes();}
            if(raw.length!=n*n*4*layers)throw new IllegalStateException("REF texture "+name);
            ByteBuffer data=ByteBuffer.allocateDirect(raw.length);data.put(raw).flip();
            int[] id=new int[1];GLES30.glGenTextures(1,id,0);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D_ARRAY,id[0]);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_REPEAT);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_REPEAT);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR_MIPMAP_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexImage3D(GLES30.GL_TEXTURE_2D_ARRAY,0,format,n,n,layers,0,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE,data);
            GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D_ARRAY);
            int err=GLES30.glGetError();
            if(err!=0){GLES30.glDeleteTextures(1,id,0);throw new IllegalStateException("REF texture GL "+err);}
            return id[0];
        }
        private void bindReferenceMap(int program,String name,int tex,int unit){
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0+unit);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D_ARRAY,tex);
            GLES30.glUniform1i(loc(program,name),unit);
        }
        private int loadGiVisibility(){
            int[] id=new int[1];
            try(InputStream s=getAssets().open("gi_visibility.rg16f")){
                byte[] raw=s.readAllBytes();
                if(raw.length!=72*560*4)throw new IllegalStateException("GI visibility size");
                ByteBuffer data=ByteBuffer.allocateDirect(raw.length).order(ByteOrder.nativeOrder());
                data.put(raw).flip();
                GLES30.glGenTextures(1,id,0);GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,id[0]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RG16F,72,560,0,GLES30.GL_RG,GLES30.GL_HALF_FLOAT,data);
                if(GLES30.glGetError()!=0)throw new IllegalStateException("GI visibility GL");
                return id[0];
            }catch(Exception e){
                GLES30.glDeleteTextures(1,id,0);
                android.util.Log.w("ZAMER_PT","GI visibility fallback",e);return 0;
            }
        }
        private int loadGiVolume(String prefix){
            int[] id=new int[1];
            try(InputStream s=getAssets().open(prefix+"gi_probes.rgba16f")){
                byte[] raw=s.readAllBytes();
                if(raw.length!=144*5*7*8)throw new IllegalStateException("GI size");
                ByteBuffer data=ByteBuffer.allocateDirect(raw.length).order(ByteOrder.nativeOrder());
                data.put(raw).flip();
                GLES30.glGenTextures(1,id,0);GLES30.glBindTexture(GLES30.GL_TEXTURE_3D,id[0]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D,GLES30.GL_TEXTURE_WRAP_R,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexImage3D(GLES30.GL_TEXTURE_3D,0,GLES30.GL_RGBA16F,144,5,7,0,GLES30.GL_RGBA,GLES30.GL_HALF_FLOAT,data);
                int err=GLES30.glGetError();
                if(err!=0)throw new IllegalStateException("GI GL "+err);
                return id[0];
            }catch(Exception e){
                GLES30.glDeleteTextures(1,id,0);
                android.util.Log.w("ZAMER_PT","GI probes unavailable",e);return 0;
            }
        }
        private int loadReflectionProbes(String prefix){
            int[] id=new int[1];
            try{
                GLES30.glGenTextures(1,id,0);
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D_ARRAY,id[0]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_REPEAT);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR_MIPMAP_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_MAX_LEVEL,4);
                for(int level=0;level<5;level++){
                    int w=128>>level,h=64>>level;
                    byte[] raw;
                    try(InputStream s=getAssets().open(prefix+"reflections_"+level+".rgba16f")){raw=s.readAllBytes();}
                    if(raw.length!=w*h*12*8)throw new IllegalStateException("Reflection size");
                    ByteBuffer data=ByteBuffer.allocateDirect(raw.length).order(ByteOrder.nativeOrder());data.put(raw).flip();
                    GLES30.glTexImage3D(GLES30.GL_TEXTURE_2D_ARRAY,level,GLES30.GL_RGBA16F,w,h,12,0,GLES30.GL_RGBA,GLES30.GL_HALF_FLOAT,data);
                }
                int err=GLES30.glGetError();
                if(err!=0)throw new IllegalStateException("Reflection GL "+err);
                return id[0];
            }catch(Exception e){
                GLES30.glDeleteTextures(1,id,0);
                android.util.Log.w("ZAMER_PT","Reflection probes unavailable",e);return 0;
            }
        }
        private void loadEnvironment(){
            photoGi=photoReflection=environmentTex=0;
            int[] id=new int[1];
            try{
                byte[] raw;
                try(InputStream s=getAssets().open("environment_day.bin")){raw=s.readAllBytes();}
                if(raw.length!=12)throw new IllegalStateException("ENV day");
                ByteBuffer day=ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN);
                for(int i=0;i<3;i++){environmentDay[i]=day.getFloat();if(!Float.isFinite(environmentDay[i])||environmentDay[i]<=0)throw new IllegalStateException("ENV day value");}
                try(InputStream s=getAssets().open("environment.rgba16f")){raw=s.readAllBytes();}
                if(raw.length!=1024*512*8)throw new IllegalStateException("ENV size");
                ByteBuffer data=ByteBuffer.allocateDirect(raw.length);data.put(raw).flip();
                GLES30.glGenTextures(1,id,0);GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,id[0]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_REPEAT);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGBA16F,1024,512,0,GLES30.GL_RGBA,GLES30.GL_HALF_FLOAT,data);
                if(GLES30.glGetError()!=0)throw new IllegalStateException("ENV GL");
                photoGi=loadGiVolume("photo_");
                photoReflection=loadReflectionProbes("photo_");
                if(photoGi==0||photoReflection==0)throw new IllegalStateException("ENV probes");
                environmentTex=id[0];
            }catch(Exception e){
                GLES30.glDeleteTextures(3,new int[]{id[0],photoGi,photoReflection},0);
                photoGi=photoReflection=environmentTex=0;
                android.util.Log.w("ZAMER_PT","Photo environment unavailable",e);
            }
        }
        private boolean usePhotoEnvironment(){return photoEnvironment&&environmentTex!=0&&photoGi!=0&&photoReflection!=0&&gameMaterials>=7&&(useHd()||useReference());}
        private int activeReflection(){
            return reflectionCombinedMode>0&&mergedReflection!=0?mergedReflection:(usePhotoEnvironment()?photoReflection:reflectionTex);
        }
        // At most one extra mip chain is resident. Switch only on explicit
        // lighting/environment changes, not while the camera is moving.
        private void prepareCombinedReflection(){
            reflectionCombinedMode=0;
            if(gameMaterials<16||!lamp||lightingMode<1||lightingMode>2||!(useHd()||useReference()))return;
            int env=usePhotoEnvironment()?1:0;
            if(mergedReflectionEnvironment!=env){
                if(mergedReflection!=0)GLES30.glDeleteTextures(1,new int[]{mergedReflection},0);
                mergedReflection=0;mergedReflectionEnvironment=-1;
                if((mergedReflectionFailedMask&(1<<env))!=0)return;
                mergedReflection=loadReflectionProbes(env==1?"photo_combined_":"combined_");
                if(mergedReflection==0){mergedReflectionFailedMask|=1<<env;return;}
                mergedReflectionEnvironment=env;
            }
            if(mergedReflection!=0)reflectionCombinedMode=lightingMode;
        }
        private int tryAstc(String name,int n,int layers,boolean array){
            if(!astcSupported)return 0;
            int[] id=new int[1];
            int target=array?GLES30.GL_TEXTURE_2D_ARRAY:GLES30.GL_TEXTURE_2D;
            // GL_COMPRESSED_RGBA_ASTC_4x4_KHR: packed PBR data is linear.
            final int format=0x93B0;
            try(InputStream in=getAssets().open(name+".zac")){
                byte[] raw=in.readAllBytes();
                AstcPayload data=AstcPayload.parse(raw,n,layers);
                GLES30.glGenTextures(1,id,0);GLES30.glBindTexture(target,id[0]);
                GLES30.glTexParameteri(target,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_REPEAT);
                GLES30.glTexParameteri(target,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_REPEAT);
                GLES30.glTexParameteri(target,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR_MIPMAP_LINEAR);
                GLES30.glTexParameteri(target,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(target,GLES30.GL_TEXTURE_BASE_LEVEL,0);
                GLES30.glTexParameteri(target,GLES30.GL_TEXTURE_MAX_LEVEL,data.levels-1);
                int offset=AstcPayload.HEADER;
                for(int level=0;level<data.levels;level++){
                    int dim=Math.max(1,n>>level);
                    int bytes=AstcPayload.levelBytes(dim,layers);
                    ByteBuffer payload=ByteBuffer.allocateDirect(bytes);
                    payload.put(raw,offset,bytes).flip();
                    if(array)GLES30.glCompressedTexImage3D(target,level,format,dim,dim,layers,0,bytes,payload);
                    else GLES30.glCompressedTexImage2D(target,level,format,dim,dim,0,bytes,payload);
                    int err=GLES30.glGetError();
                    if(err!=0)throw new IllegalStateException("ASTC level "+level+" GL "+err);
                    offset+=bytes;
                }
                astcMaps++;astcBytes+=data.payloadBytes;
                astcSaved+=AstcPayload.rawBytes(n,layers)-data.payloadBytes;
                return id[0];
            }catch(Exception e){
                if(id[0]!=0)GLES30.glDeleteTextures(1,id,0);
                android.util.Log.w("ZAMER_PT","ASTC fallback "+name,e);
                return 0;
            }
        }
        private int loadMaterialMap(String name)throws Exception{
            int compressed=tryAstc(name,1024,1,false);
            if(compressed!=0)return compressed;
            byte[] raw;
            try(InputStream in=getAssets().open(name)){raw=in.readAllBytes();}
            int n=1024;
            if(raw.length!=n*n*4)throw new IllegalStateException("Material size "+name);
            ByteBuffer data=ByteBuffer.allocateDirect(raw.length);
            data.put(raw).flip();
            int[] id=new int[1];
            GLES30.glGenTextures(1,id,0);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,id[0]);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_REPEAT);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_REPEAT);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR_MIPMAP_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGBA8,n,n,0,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE,data);
            GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D);
            int err=GLES30.glGetError();
            if(err!=0){GLES30.glDeleteTextures(1,id,0);throw new IllegalStateException("Material GL "+err);}
            return id[0];
        }
        private int uploadData(ByteBuffer source,int rows){
            int count=dataWidth*rows*4;
            if(source.remaining()<count*4)throw new IllegalArgumentException("BVH payload size");
            ByteBuffer bytes;
            if(source.isDirect()&&source.order().equals(ByteOrder.nativeOrder())){
                // Project pack already owns a native-order direct buffer.
                // Preserve the legacy upload contract of consuming the payload.
                bytes=source.slice().order(ByteOrder.nativeOrder());
                bytes.limit(count*4);
                source.position(source.position()+count*4);
            }else{
                bytes=ByteBuffer.allocateDirect(count*4).order(ByteOrder.nativeOrder());
                for(int i=0;i<count;i++)bytes.putFloat(source.getFloat());
                bytes.flip();
            }
            int[] tex=new int[1];
            GLES30.glGenTextures(1,tex,0);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,tex[0]);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGBA32F,dataWidth,rows,0,GLES30.GL_RGBA,GLES30.GL_FLOAT,bytes.asFloatBuffer());
            int err=GLES30.glGetError();
            if(err!=GLES30.GL_NO_ERROR){GLES30.glDeleteTextures(1,tex,0);throw new IllegalStateException("BVH texture GL 0x"+Integer.toHexString(err));}
            return tex[0];
        }
        void bindUnit(int program,String name,int tex,int unit){
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0+unit);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,tex);
            GLES30.glUniform1i(loc(program,name),unit);
        }
        @Override public void onSurfaceChanged(GL10 unused,int w,int h){
            screenW=w;screenH=h;deletePreviewTargets();deleteCachedAo();aoKey=-1;lastGameFrame=0;frameStats.reset();adaptivePreview.resetWindow();adaptiveEffects.resetWindow();
            try{resize();}catch(Exception e){fail(e);}
        }
        void resize(){
            if(!initialized||failed||screenW<1||screenH<1)return;
            int[] maxSize=new int[1];
            GLES30.glGetIntegerv(GLES30.GL_MAX_TEXTURE_SIZE,maxSize,0);
            float aspect=(float)screenW/screenH;
            int pixelCap=(int)Math.sqrt(8294400.0*aspect);
            // Project presets describe the long edge, independent of orientation.
            int targetWidth=projectMode?Math.max(1,Math.round(requestedWidth*Math.min(1f,aspect))):requestedWidth;
            width=Math.max(1,Math.min(targetWidth,Math.min(maxSize[0],Math.min((int)(maxSize[0]*aspect),pixelCap))));
            width=Math.max(1,width/(1<<rtScale));
            height=Math.max(1,Math.round(width/aspect));
            if(projectMode&&rtScale==0&&aspect<1&&targetWidth==width&&requestedWidth<=maxSize[0])
                height=requestedWidth;
            releasePhotoTargets();
            if(mode!=1)ensurePhotoTargets();
            reset();
        }
        // Photo accumulation has no consumers during continuous REALTIME.
        // Allocate on demand only when the photo branch will actually draw.
        private void releasePhotoTargets(){
            deleteBuffers();deleteFsr();deleteGuide();deleteCache();deletePhotoMeter();
            cacheUnavailable=false;precision=0;
        }
        private void ensurePhotoTargets(){
            if(textures[0]!=0&&textures[1]!=0)return;
            precision=0;
            if(!allocate(GLES30.GL_RGBA16F,GLES30.GL_HALF_FLOAT)){
                deleteBuffers();precision=1;
                if(!allocate(GLES30.GL_RGBA8,GLES30.GL_UNSIGNED_BYTE)){
                    deleteBuffers();throw new IllegalStateException("Нет подходящего framebuffer");
                }
            }
        }
        private String fsrSource(String name)throws Exception{
            return asset(name).replace("#include \"ffx_a.h\"",asset("ffx_a.h")).replace("#include \"ffx_fsr1.h\"",asset("ffx_fsr1.h"));
        }
        private void deleteFsr(){
            GLES30.glDeleteTextures(2,new int[]{fsrInput,fsrOutput},0);
            GLES30.glDeleteFramebuffers(2,new int[]{fsrInputFbo,fsrOutputFbo},0);
            fsrInput=fsrInputFbo=fsrOutput=fsrOutputFbo=0;
        }
        private int[] fsrTarget(int w,int h){return colorTarget(w,h,false);}
        private int[] colorTarget(int w,int h,boolean hdr){
            int[] t=new int[1],f=new int[1];
            GLES30.glGenTextures(1,t,0);GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,t[0]);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,hdr?GLES30.GL_RGBA16F:GLES30.GL_RGBA8,w,h,0,GLES30.GL_RGBA,hdr?GLES30.GL_HALF_FLOAT:GLES30.GL_UNSIGNED_BYTE,null);
            GLES30.glGenFramebuffers(1,f,0);GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,f[0]);
            GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,t[0],0);
            int framebufferStatus=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER);
            int err=GLES30.glGetError();
            if(framebufferStatus!=GLES30.GL_FRAMEBUFFER_COMPLETE||err!=0){
                GLES30.glDeleteTextures(1,t,0);GLES30.glDeleteFramebuffers(1,f,0);return null;
            }
            return new int[]{t[0],f[0]};
        }
        private void deletePhotoMeter(){
            if(photoMeterTex!=0)GLES30.glDeleteTextures(1,new int[]{photoMeterTex},0);
            if(photoMeterFbo!=0)GLES30.glDeleteFramebuffers(1,new int[]{photoMeterFbo},0);
            photoMeterTex=photoMeterFbo=0;photoMeterSample=-1;
        }
        // Independent, GPU-only metering from completed linear photo samples.
        // Realtime exposure history must never leak into a still image.
        private void updatePhotoMeter(boolean finished){
            if(!projectMode||precision!=0||exposureProgram==0||photoMeterUnavailable||index<1)return;
            if(photoMeterSample==index)return;
            if(photoMeterSample>=0&&!finished&&index-photoMeterSample<8)return;
            if(photoMeterTex==0){
                int[] t=colorTarget(1,1,true);
                if(t==null){photoMeterUnavailable=true;return;}
                photoMeterTex=t[0];photoMeterFbo=t[1];
            }
            GLES30.glDisable(GLES30.GL_DEPTH_TEST);GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,photoMeterFbo);
            GLES30.glViewport(0,0,1,1);
            GLES30.glUseProgram(exposureProgram);
            bind(exposureProgram,"image",textures[current]);
            // Bind an unrelated texture, even though valid=0, to avoid feedback.
            bindUnit(exposureProgram,"previous",textures[current],1);
            GLES30.glUniform1f(loc(exposureProgram,"dt"),.1f);
            GLES30.glUniform1i(loc(exposureProgram,"valid"),0);
            GLES30.glUniform1i(loc(exposureProgram,"photographic"),1);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            if(GLES30.glGetError()!=GLES30.GL_NO_ERROR){deletePhotoMeter();photoMeterUnavailable=true;return;}
            photoMeterSample=index;
        }
        private void photoToneUniforms(){
            GLES30.glUniform1i(loc(display,"projectPhotoTone"),projectMode?1:0);
            boolean valid=projectMode&&precision==0&&photoMeterSample>=0&&photoMeterTex!=0;
            GLES30.glUniform1i(loc(display,"photoAutoExposure"),valid?1:0);
            bindUnit(display,"photoExposureMap",valid?photoMeterTex:textures[current],2);
        }
        private boolean drawFsr(){
            if(!fsr||fsrEasu==0||fsrRcas==0||width>=screenW||height>=screenH)return false;
            if(fsrInput==0){
                int[] a=fsrTarget(width,height),b=fsrTarget(screenW,screenH);
                if(a!=null){fsrInput=a[0];fsrInputFbo=a[1];}
                if(b!=null){fsrOutput=b[0];fsrOutputFbo=b[1];}
                if(a==null||b==null){GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);deleteFsr();fsrEasu=0;return false;}
            }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fsrInputFbo);GLES30.glViewport(0,0,width,height);
            GLES30.glUseProgram(display);bind(display,"image",textures[current]);photoToneUniforms();
            GLES30.glUniform2f(loc(display,"size"),width,height);
            GLES30.glUniform1i(loc(display,"lowPrecision"),precision);
            GLES30.glUniform1i(loc(display,"denoise"),DenoisePolicy.filter(denoiseMode,index,true));
            GLES30.glUniform1i(loc(display,"samples"),index);
            boolean guide=fastCache&&cacheReady&&!cacheUnavailable&&precision==0;
            GLES30.glUniform1i(loc(display,"guided"),guide?1:0);
            bindUnit(display,"guideDepth",guide?cacheTextures[0]:textures[current],3);
            bindUnit(display,"guideNormal",guide?cacheTextures[1]:textures[current],4);
            bindUnit(display,"guideAlbedo",guide?cacheTextures[3]:textures[current],5);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fsrOutputFbo);GLES30.glViewport(0,0,screenW,screenH);
            GLES30.glUseProgram(fsrEasu);bind(fsrEasu,"image",fsrInput);
            GLES30.glUniform2f(loc(fsrEasu,"size"),screenW,screenH);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
            GLES30.glUseProgram(fsrRcas);bind(fsrRcas,"image",fsrOutput);
            GLES30.glUniform1f(loc(fsrRcas,"sharpness"),1.0f);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            if(GLES30.glGetError()!=0){deleteFsr();fsrEasu=0;return false;}
            return true;
        }
        private void deleteGuide(){
            if(guideFbo!=0)GLES30.glDeleteFramebuffers(1,new int[]{guideFbo},0);
            if(guideZ!=0)GLES30.glDeleteRenderbuffers(1,new int[]{guideZ},0);
            GLES30.glDeleteTextures(4,fullGuide,0);
            guideFbo=guideZ=guideW=guideH=0;fullGuide=new int[4];fullReady=false;
        }
        private boolean buildGuide(){
            if(fullReady)return true;
            if(upscaleProgram==0||hybridProgram==0||!hybridReady||rtScale==0||precision!=0)return false;
            int w=screenW,h=screenH;
            if((long)w*h>2500000L)return false;
            if(guideFbo==0){
                int[] id=new int[1], attachments=new int[4];
                GLES30.glGenFramebuffers(1,id,0);guideFbo=id[0];
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,guideFbo);
                GLES30.glGenTextures(4,fullGuide,0);
                for(int i=0;i<4;i++){
                    GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,fullGuide[i]);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                    GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGBA16F,w,h,0,GLES30.GL_RGBA,GLES30.GL_HALF_FLOAT,null);
                    attachments[i]=GLES30.GL_COLOR_ATTACHMENT0+i;
                    GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,attachments[i],GLES30.GL_TEXTURE_2D,fullGuide[i],0);
                }
                GLES30.glDrawBuffers(4,attachments,0);
                GLES30.glGenRenderbuffers(1,id,0);guideZ=id[0];
                GLES30.glBindRenderbuffer(GLES30.GL_RENDERBUFFER,guideZ);
                GLES30.glRenderbufferStorage(GLES30.GL_RENDERBUFFER,GLES30.GL_DEPTH_COMPONENT24,w,h);
                GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_RENDERBUFFER,guideZ);
                if(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)!=GLES30.GL_FRAMEBUFFER_COMPLETE||GLES30.glGetError()!=0){deleteGuide();return false;}
                guideW=w;guideH=h;
            }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,guideFbo);
            GLES30.glViewport(0,0,w,h);GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDepthFunc(GLES30.GL_LESS);
            GLES30.glClearColor(0,0,0,0);GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT|GLES30.GL_DEPTH_BUFFER_BIT);
            GLES30.glUseProgram(hybridProgram);
            eyeUniform(hybridProgram);GLES30.glUniform1f(loc(hybridProgram,"yaw"),yaw);GLES30.glUniform1f(loc(hybridProgram,"pitch"),pitch);
            GLES30.glUniform1f(loc(hybridProgram,"aspect"),(float)width/height);
            drawGameGeometry();GLES30.glDisable(GLES30.GL_DEPTH_TEST);
            fullReady=GLES30.glGetError()==0;return fullReady;
        }
        private void deleteCache(){
            if(cacheDepthBuffer!=0)GLES30.glDeleteRenderbuffers(1,new int[]{cacheDepthBuffer},0);
            cacheDepthBuffer=0;hybridReady=false;
            if(cacheFbo!=0)GLES30.glDeleteFramebuffers(1,new int[]{cacheFbo},0);
            GLES30.glDeleteTextures(4,cacheTextures,0);
            cacheFbo=0;cacheTextures=new int[4];cacheReady=false;cacheY=0;
            cacheWidth=0;cacheHeight=0;
        }
        private boolean ensureCache(){
            if(!fastCache||primaryProgram==0||precision!=0||cacheUnavailable||
                    (long)width*height>2500000L)return false;
            if(cacheFbo!=0&&cacheWidth==width&&cacheHeight==height)return true;
            deleteCache();
            int[] ids=new int[1];
            GLES30.glGenFramebuffers(1,ids,0);cacheFbo=ids[0];
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,cacheFbo);
            GLES30.glGenTextures(4,cacheTextures,0);
            int[] attachments=new int[4];
            for(int i=0;i<4;i++){
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,cacheTextures[i]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGBA16F,width,height,0,GLES30.GL_RGBA,GLES30.GL_HALF_FLOAT,null);
                attachments[i]=GLES30.GL_COLOR_ATTACHMENT0+i;
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,attachments[i],GLES30.GL_TEXTURE_2D,cacheTextures[i],0);
            }
            GLES30.glDrawBuffers(4,attachments,0);
            GLES30.glGenRenderbuffers(1,ids,0);cacheDepthBuffer=ids[0];
            GLES30.glBindRenderbuffer(GLES30.GL_RENDERBUFFER,cacheDepthBuffer);
            GLES30.glRenderbufferStorage(GLES30.GL_RENDERBUFFER,GLES30.GL_DEPTH_COMPONENT24,width,height);
            GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_RENDERBUFFER,cacheDepthBuffer);
            boolean ok=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)==GLES30.GL_FRAMEBUFFER_COMPLETE;
            int err=GLES30.glGetError();
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
            if(!ok||err!=GLES30.GL_NO_ERROR){
                deleteCache();cacheUnavailable=true;
                android.util.Log.w("ZAMER_PT","Cache framebuffer unavailable");
                return false;
            }
            cacheWidth=width;cacheHeight=height;return true;
        }
        private void sceneUniforms(int p){
            boolean hd=useHd();
            exterior(p,13);
            bindReferenceMap(p,"projectBaseMaps",projectMaps,10);
            bindReferenceMap(p,"projectNormalMaps",projectMode?refNormal:0,11);
            bindReferenceMap(p,"projectOrmMaps",projectMode?refOrm:0,12);
            if(projectMode){
                int room=roomScan!=0?roomScan:roomMaps;
                GLES30.glUniform1i(loc(p,"photoRoomReady"),room!=0?1:0);
                GLES30.glUniform1i(loc(p,"photoRoomScanned"),roomScan!=0?1:0);
                bindReferenceMap(p,"photoRoom",room,9);
            }
            bindUnit(p,"bvhData",hd?hdBvhTexture:bvhTexture,1);
            bindUnit(p,"triangleData",hd?hdTriangleTexture:triangleTexture,2);
            GLES30.glUniform1i(loc(p,"nodeCount"),hd?hdNodeCount:nodeCount);
            GLES30.glUniform1i(loc(p,"meshMode"),hd?2:meshMode?1:0);
            GLES30.glUniform2f(loc(p,"resolution"),width,height);
            eyeUniform(p);
            GLES30.glUniform1f(loc(p,"yaw"),yaw);GLES30.glUniform1f(loc(p,"pitch"),pitch);
        }
        private void buildCacheStripe(){
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,cacheFbo);
            GLES30.glViewport(0,0,width,height);
            if(!projectMode&&hybrid&&hybridProgram!=0){
                GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
                GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDepthFunc(GLES30.GL_LESS);
                GLES30.glClearColor(0,0,0,0);GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT|GLES30.GL_DEPTH_BUFFER_BIT);
                GLES30.glUseProgram(hybridProgram);
                eyeUniform(hybridProgram);GLES30.glUniform1f(loc(hybridProgram,"yaw"),yaw);
                GLES30.glUniform1f(loc(hybridProgram,"pitch"),pitch);
                GLES30.glUniform1f(loc(hybridProgram,"aspect"),(float)width/height);
                drawGameGeometry();
                GLES30.glDisable(GLES30.GL_DEPTH_TEST);
                if(GLES30.glGetError()==GLES30.GL_NO_ERROR){cacheY=height;cacheReady=true;hybridReady=true;return;}
                hybridProgram=0;
            }
            GLES30.glUseProgram(primaryProgram);sceneUniforms(primaryProgram);
            int rows=Math.min(height-cacheY,Math.max(1,(projectMode?49152:320000)/width));
            GLES30.glEnable(GLES30.GL_SCISSOR_TEST);
            GLES30.glScissor(0,cacheY,width,rows);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
            cacheY+=rows;
            int err=GLES30.glGetError();
            if(err!=GLES30.GL_NO_ERROR){
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);deleteCache();cacheUnavailable=true;
            }else if(cacheY>=height)cacheReady=true;
        }
        private void deleteBuffers(){
            GLES30.glDeleteFramebuffers(2,fbos,0);GLES30.glDeleteTextures(2,textures,0);
            fbos=new int[2];textures=new int[2];
            while(GLES30.glGetError()!=GLES30.GL_NO_ERROR){}
        }
        private boolean allocate(int format,int type){
            GLES30.glGenTextures(2,textures,0);GLES30.glGenFramebuffers(2,fbos,0);
            for(int i=0;i<2;i++){
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,textures[i]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,format,width,height,0,GLES30.GL_RGBA,type,null);
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fbos[i]);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,textures[i],0);
                if(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)!=GLES30.GL_FRAMEBUFFER_COMPLETE||GLES30.glGetError()!=GLES30.GL_NO_ERROR){
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);return false;
                }
            }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);return true;
        }
        void reset(){
            invalidateCameraReuse();
            aaSamples=aaPhase=0;
            // Camera input invalidates AA but must not interrupt the AUTO frame-time window.
            if(query!=0){GLES30.glDeleteQueries(1,new int[]{query},0);query=0;}
            queryPending=false;earlyDone=false;
            fullReady=false;index=0;current=0;tileY=0;cacheReady=false;hybridReady=false;cacheY=0;completedSeconds=0;start=System.nanoTime();photoMeterSample=-1;
            if(!projectMode||mode!=1)report("GPU: "+gpu+" · "+width+"×"+height+" · накопление");
            surface.requestRender();
        }
        void fail(Exception e){
            failed=true;revealProject();report("Ошибка GPU: "+e.getMessage());android.util.Log.e("ZAMER_PT","Renderer failed",e);
        }
        // Select the same mesh for preview, guides, primary rays and secondary rays.
        private boolean useHd(){return !projectMode&&meshMode&&hdFurniture&&hdNodeCount>0&&preview!=null&&preview.hdVao!=0;}
        private boolean referenceReady(){return preview!=null&&preview.refVao!=0&&refBase!=0&&refNormal!=0&&refOrm!=0;}
        private boolean useReference(){return !projectMode&&mode==1&&meshMode&&referenceFurniture&&referenceReady();}
        private void drawGameGeometry(){if(projectMode){if(cutWalls()&&projectScene!=null){if(planWalls){projectScene.drawCut(projectBody);}else{ProjectSceneAdapter.drawRange(projectBody,0,projectScene.floorEnd);projectScene.opaque(projectBody,projectScene.wallEnd,projectScene.bodyCount);}}else projectScene.opaque(projectBody,0,projectScene.bodyCount);if(!elevationView()&&(!planView()||planRoof&&!topView()))ProjectSceneAdapter.drawRange(projectRoof,0,planView()?projectScene.ceilingEnd:projectScene.roofCount);GLES30.glBindVertexArray(0);return;}if(useReference())preview.drawReference();else if(useHd())preview.drawHd();else preview.draw(meshMode);}
        // Realtime shell details are excluded from photo-mode primary guides/BVH.
        private void drawPreviewGeometry(){drawGameGeometry();if(!projectMode)preview.drawRoomDetails();}
        // Camera-only passes share the conservative visibility test. Light
        // projections continue to draw the complete geometry.
        private void drawSheets(int program){
            if(!projectMode||projectScene==null||!projectScene.hasGlass())return;
            GLES30.glUseProgram(program);
            GLES30.glDepthMask(false);GLES30.glEnable(GLES30.GL_BLEND);
            GLES30.glBlendFuncSeparate(GLES30.GL_SRC_ALPHA,GLES30.GL_ONE_MINUS_SRC_ALPHA,GLES30.GL_ONE,GLES30.GL_ONE_MINUS_SRC_ALPHA);
            projectScene.glass(projectBody,eyeX(),eyeY(),eyeZ(),!planView()||planWalls,!planView()&&!elevationView());
            GLES30.glBindVertexArray(0);GLES30.glDisable(GLES30.GL_BLEND);GLES30.glDepthMask(true);
        }
        private void drawCameraGeometry(float jx,float jy){
            if(projectMode){
                if(planView()||elevationView()){drawGameGeometry();return;}
                projectScene.visibleBody(projectBody,new FrustumCull(eyeX(),eyeY(),eyeZ(),yaw,pitch,(float)screenW/screenH,jx,jy,cameraTanHalf()),eyeX(),eyeY(),eyeZ());
                ProjectSceneAdapter.draw(projectRoof);GLES30.glBindVertexArray(0);
                return;
            }
            FrustumCull c=new FrustumCull(walk.x,WalkCamera.HEIGHT,walk.z,yaw,pitch,(float)screenW/screenH,jx,jy,cameraTanHalf());
            if(useReference()||useHd())preview.drawVisible(useReference(),c);
            else if(meshMode)preview.drawNormalVisible(c);
            else{preview.culledTriangles=0;preview.submittedTriangles=preview.boxCount/3;preview.drawCalls=1;preview.draw(false);}
            preview.drawRoomDetails();
        }
        private int aoCulledTriangles=0;
        private void deleteCachedAo(){
            if(aoGeometryAttached&&aoFbo!=0){
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aoFbo);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,0,0);
                GLES30.glDrawBuffers(1,new int[]{GLES30.GL_NONE},0);
                GLES30.glReadBuffer(GLES30.GL_NONE);
            }
            GLES30.glDeleteTextures(2,new int[]{aoGeometryTex,aoCachedTex},0);
            GLES30.glDeleteFramebuffers(1,new int[]{aoCachedFbo},0);
            aoGeometryTex=aoCachedTex=aoCachedFbo=0;
            aoGeometryAttached=cachedAoActive=false;aoCachedGeneration=-1;aoKey=-1;
        }
        private boolean ensureCachedAo(){
            if(mode!=1||effectiveAo()!=3||cachedAoUnavailable||aoGeometryProgram==0||aoCachedProgram==0){
                if(aoGeometryTex!=0||aoCachedTex!=0)deleteCachedAo();
                return false;
            }
            if(aoGeometryAttached&&aoCachedFbo!=0)return true;
            try{
                int[] geometry=colorTarget(aoW,aoH,false);
                if(geometry==null)throw new IllegalStateException("AO geometry");
                aoGeometryTex=geometry[0];
                GLES30.glDeleteFramebuffers(1,new int[]{geometry[1]},0);
                int[] out=colorTarget(aoW,aoH,false);
                if(out==null)throw new IllegalStateException("AO cache");
                aoCachedTex=out[0];aoCachedFbo=out[1];
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aoFbo);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,aoGeometryTex,0);
                aoGeometryAttached=true;
                GLES30.glDrawBuffers(1,new int[]{GLES30.GL_COLOR_ATTACHMENT0},0);
                GLES30.glReadBuffer(GLES30.GL_COLOR_ATTACHMENT0);
                int status=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER),err=GLES30.glGetError();
                if(status!=GLES30.GL_FRAMEBUFFER_COMPLETE||err!=0)throw new IllegalStateException("AO framebuffer "+err);
                aoKey=-1;return true;
            }catch(Exception e){
                deleteCachedAo();cachedAoUnavailable=true;
                android.util.Log.w("ZAMER_PT","Cached AO fallback",e);return false;
            }
        }
        private boolean updateCachedAo(boolean depthReady){
            if(!depthReady||!aoGeometryAttached||effectiveAo()!=3||cachedAoUnavailable)return false;
            if(aoCachedGeneration==aoGeneration)return true;
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aoCachedFbo);
            GLES30.glViewport(0,0,aoW,aoH);
            GLES30.glDisable(GLES30.GL_DEPTH_TEST);
            GLES30.glUseProgram(aoCachedProgram);
            bind(aoCachedProgram,"aoDepthMap",aoTex);
            bindUnit(aoCachedProgram,"geometryMap",aoGeometryTex,1);
            GLES30.glUniform2f(loc(aoCachedProgram,"viewportSize"),aoW,aoH);
            eyeUniform(aoCachedProgram);GLES30.glUniform1f(loc(aoCachedProgram,"yaw"),yaw);
            GLES30.glUniform1f(loc(aoCachedProgram,"pitch"),pitch);
            GLES30.glUniform1f(loc(aoCachedProgram,"aspect"),(float)screenW/screenH);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            int err=GLES30.glGetError();
            if(err!=0){deleteCachedAo();cachedAoUnavailable=true;return false;}
            aoCachedGeneration=aoGeneration;return true;
        }
        private long lastTravel;
        private boolean poseChanging;
        private int projectTier(){
            if(previewQuality!=4)return previewQuality;
            if(!projectMode||projectView!=1)return adaptivePreview.tier();
            // Keep the low-cost attachment through brief pauses in a gesture.
            return fastTravel?Math.max(3,adaptivePreview.tier()):1;
        }
        private boolean fastTravel;
        private boolean aoDepth(){
            if(aoProgram==0)return false;
            int aoTier=mode==1&&previewQuality==4&&!effectiveScreenGi()?projectTier():1;
            int w=Math.max(1,PreviewQuality.dimension(screenW,aoTier)/2);
            int h=Math.max(1,PreviewQuality.dimension(screenH,aoTier)/2);
            if(aoTex==0||aoW!=w||aoH!=h){
                deleteCachedAo();
                GLES30.glDeleteTextures(1,new int[]{aoTex},0);GLES30.glDeleteFramebuffers(1,new int[]{aoFbo},0);
                int[] ids=new int[1];GLES30.glGenTextures(1,ids,0);aoTex=ids[0];
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,aoTex);
                GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_DEPTH_COMPONENT24,w,h,0,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT,null);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glGenFramebuffers(1,ids,0);aoFbo=ids[0];
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aoFbo);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_TEXTURE_2D,aoTex,0);
                GLES30.glDrawBuffers(1,new int[]{GLES30.GL_NONE},0);GLES30.glReadBuffer(GLES30.GL_NONE);
                if(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)!=GLES30.GL_FRAMEBUFFER_COMPLETE){aoProgram=0;return false;}
                aoW=w;aoH=h;aoKey=-1;
            }
            boolean packed=ensureCachedAo();
            int key=(useReference()?3:useHd()?2:meshMode?1:0)*3+(packed?(gameMaterials>=3?2:1):0);
            if(aoKey==key&&aoYaw==yaw&&aoPitch==pitch)return true;
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aoFbo);GLES30.glViewport(0,0,w,h);
            GLES30.glDisable(GLES30.GL_SCISSOR_TEST);GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDepthFunc(GLES30.GL_LESS);
            GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);
            if(packed)GLES30.glClearBufferfv(GLES30.GL_COLOR,0,new float[]{.5f,.5f,.5f,0},0);
            int program=packed?aoGeometryProgram:aoProgram;
            GLES30.glUseProgram(program);
            eyeUniform(program);GLES30.glUniform1f(loc(program,"yaw"),yaw);GLES30.glUniform1f(loc(program,"pitch"),pitch);
            GLES30.glUniform1f(loc(program,"aspect"),(float)screenW/screenH);
            GLES30.glUniform2f(loc(program,"jitterNdc"),0,0);
            if(packed)GLES30.glUniform1i(loc(program,"gameMaterials"),gameMaterials);
            drawCameraGeometry(0f,0f);
            aoCulledTriangles=preview.culledTriangles;
            aoKey=key;aoYaw=yaw;aoPitch=pitch;aoGeneration++;
            return true;
        }
        // Two inward-facing views per window, in a 4x4 atlas. Static measured
        // geometry changes only when a new project snapshot is loaded.
        private void initProjectShadows(){
            if(projectScene==null||projectScene.windowCount==0)return;
            try{
                projectShadowProgram=program(
                    "#version 300 es\nlayout(location=0) in vec3 position; uniform vec3 lightOrigin; uniform vec2 lightAxis; uniform float side; void main(){vec3 d=position-lightOrigin;vec3 normal=vec3(-lightAxis.y,0.,lightAxis.x)*side;float z=dot(d,normal);gl_Position=vec4(dot(d.xz,lightAxis)*.18,d.y*.18,1.0011673476*z-.0700408572,z);}",
                    "#version 300 es\nprecision highp float;void main(){}");
                initShadowAtlas();
            }catch(Exception e){
                projectShadowFailed=true;
                android.util.Log.w("ZAMER_PT","Project window shadows unavailable",e);
            }
        }
        private void updateProjectShadows(){
            if(projectShadowFailed||projectShadowProgram==0||shadowAtlasFbo==0||
               projectScene==null||projectShadowTiles>=projectScene.windowCount*2)return;
            // Build at most one 512px tile per frame; never rebuild on camera motion.
            int tile=projectShadowTiles,i=tile/2,k=i*4;
            float side=tile%2==0?1f:-1f;
            float[] c=projectScene.windowCenter,a=projectScene.windowAxis;
            float nx=-a[k+1]*side,nz=a[k]*side,offset=c[k+3]+.025f;
            int x=(tile%4)*512,y=(tile/4)*512;
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowAtlasFbo);
            GLES30.glViewport(x,y,512,512);
            GLES30.glEnable(GLES30.GL_SCISSOR_TEST);GLES30.glScissor(x,y,512,512);
            GLES30.glDisable(GLES30.GL_CULL_FACE);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDepthMask(true);GLES30.glDepthFunc(GLES30.GL_LESS);
            GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);
            GLES30.glUseProgram(projectShadowProgram);
            GLES30.glUniform3f(loc(projectShadowProgram,"lightOrigin"),c[k]+nx*offset,c[k+1],c[k+2]+nz*offset);
            GLES30.glUniform2f(loc(projectShadowProgram,"lightAxis"),a[k],a[k+1]);
            GLES30.glUniform1f(loc(projectShadowProgram,"side"),side);
            // Shadow atlas represents the closed apartment, not the plan cutaway.
            projectScene.submit(projectBody,new FrustumCull(c[k]+nx*offset,c[k+1],c[k+2]+nz*offset,nx,nz),0,0,0,false);
            ProjectSceneAdapter.draw(projectRoof);GLES30.glBindVertexArray(0);
            GLES30.glDisable(GLES30.GL_SCISSOR_TEST);GLES30.glDisable(GLES30.GL_DEPTH_TEST);
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
            int err=GLES30.glGetError();
            if(err==0){projectShadowTiles++;screenGiSamples=0;taaValid=false;}
            else{projectShadowFailed=true;projectShadowTiles=0;
                android.util.Log.w("ZAMER_PT","Project window shadows GL "+err);}
        }
        private void initShadowAtlas(){
            int[] ids=new int[1];
            GLES30.glGenTextures(1,ids,0);shadowAtlasTex=ids[0];
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,shadowAtlasTex);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_DEPTH_COMPONENT24,2048,2048,0,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT,null);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glGenFramebuffers(1,ids,0);shadowAtlasFbo=ids[0];
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowAtlasFbo);
            GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_TEXTURE_2D,shadowAtlasTex,0);
            GLES30.glDrawBuffers(1,new int[]{GLES30.GL_NONE},0);GLES30.glReadBuffer(GLES30.GL_NONE);
            boolean valid=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)==GLES30.GL_FRAMEBUFFER_COMPLETE;
            int err=GLES30.glGetError();
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
            if(!valid||err!=0){
                GLES30.glDeleteTextures(1,new int[]{shadowAtlasTex},0);
                GLES30.glDeleteFramebuffers(1,new int[]{shadowAtlasFbo},0);
                shadowAtlasTex=shadowAtlasFbo=0;
                throw new IllegalStateException("Shadow atlas GL "+err);
            }
        }
        private void updateShadowAtlas(int key){
            if(shadowAtlasFbo==0||atlasMesh==key)return;
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowAtlasFbo);
            GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDepthFunc(GLES30.GL_LESS);
            GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);
            GLES30.glUseProgram(shadowProgram);
            for(int i=0;i<4;i++){
                GLES30.glViewport((i%2)*1024,(i/2)*1024,1024,1024);
                GLES30.glUniform3f(loc(shadowProgram,"lightOrigin"),i%2==0?-.45f:.45f,i<2?1.2f:1.9f,-2.11f);
                drawPreviewGeometry();
            }
            int err=GLES30.glGetError();
            if(err==0)atlasMesh=key;
            else{
                GLES30.glDeleteTextures(1,new int[]{shadowAtlasTex},0);
                GLES30.glDeleteFramebuffers(1,new int[]{shadowAtlasFbo},0);
                shadowAtlasTex=shadowAtlasFbo=0;atlasMesh=-1;
                android.util.Log.w("ZAMER_PT","Shadow atlas fallback: "+err);
            }
        }
        private void deletePreviewTargets(){
            deleteGameUpscale();deleteScreenGi();
            deleteSsrTargets();deleteBloomTargets();deleteTaaTargets();deleteVolumeTarget();deleteExposureTargets();
            GLES30.glDeleteTextures(3,aaTextures,0);
            GLES30.glDeleteFramebuffers(3,aaFbos,0);
            if(aaDepth!=0)GLES30.glDeleteRenderbuffers(1,new int[]{aaDepth},0);
            aaTextures=new int[3];aaFbos=new int[3];
            aaW=aaH=aaDepth=aaCurrent=aaSamples=aaPhase=aaTargetCount=0;
            aaActive=false;aaHdr=false;
        }
        private boolean ensurePreviewTargets(){
            boolean hdr=(hdrMode!=0||effectiveSsr()&&!ssrUnavailable||effectiveCamera()!=0&&!cameraUnavailable||effectiveVolume()!=0&&!volumeUnavailable||effectiveScreenGi()&&!screenGiUnavailable)&&!hdrUnavailable;
            if(mode!=1||(previewQuality==0&&!hdr&&(!taaRequested||taaUnavailable))||aaUnavailable||aaResolveProgram==0||aaPresentProgram==0){
                if(aaTextures[0]!=0)deletePreviewTargets();
                return false;
            }
            int tier=projectTier();
            int w=PreviewQuality.dimension(screenW,tier),h=PreviewQuality.dimension(screenH,tier);
            int count=GameProfile.colorTargets(previewQuality!=0||taaRequested&&!taaUnavailable);
            if(aaTextures[0]!=0&&aaW==w&&aaH==h&&aaHdr==hdr&&aaTargetCount==count)return true;
            deletePreviewTargets();
            try{
                for(int i=0;i<count;i++){
                    int[] target=colorTarget(w,h,hdr);
                    if(target==null)throw new IllegalStateException("AA target");
                    aaTextures[i]=target[0];aaFbos[i]=target[1];
                    GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,aaTextures[i]);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                }
                int[] depth=new int[1];
                GLES30.glGenRenderbuffers(1,depth,0);aaDepth=depth[0];
                GLES30.glBindRenderbuffer(GLES30.GL_RENDERBUFFER,aaDepth);
                GLES30.glRenderbufferStorage(GLES30.GL_RENDERBUFFER,GLES30.GL_DEPTH_COMPONENT24,w,h);
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaFbos[0]);
                GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_RENDERBUFFER,aaDepth);
                int framebufferStatus=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER);
                int err=GLES30.glGetError();
                if(framebufferStatus!=GLES30.GL_FRAMEBUFFER_COMPLETE||err!=0)throw new IllegalStateException("AA depth");
                aaW=w;aaH=h;aaCurrent=1;aaHdr=hdr;aaTargetCount=count;
                return true;
            }catch(Exception e){
                deletePreviewTargets();
                // Isolate unsupported FP16 rendering from the original RGBA8 AA path.
                if(hdr){
                    hdrUnavailable=true;
                    android.util.Log.w("ZAMER_PT","HDR framebuffer fallback",e);
                    return ensurePreviewTargets();
                }
                aaUnavailable=true;
                android.util.Log.w("ZAMER_PT","Preview AA fallback",e);return false;
            }finally{GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);}
        }
        private void deleteSsrTargets(){
            deleteHalfSsr();
            GLES30.glDeleteTextures(4,new int[]{ssrDepth,ssrNormal,ssrResponse,ssrColor},0);
            GLES30.glDeleteFramebuffers(1,new int[]{ssrFbo},0);
            ssrDepth=ssrNormal=ssrResponse=ssrColor=ssrFbo=0;ssrActive=false;
        }
        private int ssrTexture(int internal,int format,int type){
            int[] id=new int[1];GLES30.glGenTextures(1,id,0);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,id[0]);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,internal,aaW,aaH,0,format,type,null);
            int err=GLES30.glGetError();
            if(err!=0){GLES30.glDeleteTextures(1,id,0);throw new IllegalStateException("SSR texture "+err);}
            return id[0];
        }
        private void restorePreviewDepth(){
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaFbos[0]);
            GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT1,GLES30.GL_TEXTURE_2D,0,0);
            GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT2,GLES30.GL_TEXTURE_2D,0,0);
            GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_RENDERBUFFER,aaDepth);
            GLES30.glDrawBuffers(1,new int[]{GLES30.GL_COLOR_ATTACHMENT0},0);
        }
        private int fxStage(){return autoEffects&&mode==1?adaptiveEffects.stage():0;}
        private boolean effectiveSsr(){return !(fastTravel&&walkFxAuto)&&!planView()&&ssrRequested&&AdaptiveEffects.ssr(fxStage());}
        private boolean effectiveScreenGi(){return !(fastTravel&&walkFxAuto)&&!planView()&&screenGiRequested&&AdaptiveEffects.gi(fxStage());}
        private int effectiveVolume(){return projectMode?0:WalkRenderBudget.volume(walkReduced,AdaptiveEffects.volume(fxStage())?volumeMode:0);}
        private int effectiveCamera(){return planView()?0:AdaptiveEffects.camera(fxStage(),cameraMode);}
        private boolean depthReadyLabel(){return aoKey>=0&&(effectiveAo()!=2||effectiveVolume()!=0);}
        private int effectiveAo(){return topView()||elevationView()?2:planView()?1:AdaptiveEffects.ao(fxStage(),aoMode);}
        private boolean fastGi(){return fxStage()>=2||(mode==1&&previewQuality==3&&!screenGiRequested&&!ssrRequested);}
        private int effectiveShadow(){return AdaptiveEffects.shadow(fxStage(),softWindow?(fastShadow?2:1):0);}
        private boolean ensureSsrTargets(){
            if(!aaActive||!aaHdr||!effectiveSsr()||ssrUnavailable||ssrProgram==0||(!projectMode&&(gameMaterials<7||reflectionTex==0||!(useHd()||useReference())))){
                if(ssrFbo!=0){if(aaFbos[0]!=0)restorePreviewDepth();deleteSsrTargets();}
                return false;
            }
            if(ssrFbo!=0)return true;
            try{
                ssrDepth=ssrTexture(GLES30.GL_DEPTH_COMPONENT24,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT);
                ssrNormal=ssrTexture(GLES30.GL_RGBA8,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE);
                ssrResponse=ssrTexture(GLES30.GL_RGBA8,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE);
                int[] out=colorTarget(aaW,aaH,true);
                if(out==null)throw new IllegalStateException("SSR color");
                ssrColor=out[0];ssrFbo=out[1];
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,ssrColor);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaFbos[0]);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_TEXTURE_2D,ssrDepth,0);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT1,GLES30.GL_TEXTURE_2D,ssrNormal,0);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT2,GLES30.GL_TEXTURE_2D,ssrResponse,0);
                GLES30.glDrawBuffers(3,new int[]{GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_COLOR_ATTACHMENT1,GLES30.GL_COLOR_ATTACHMENT2},0);
                int status=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER),err=GLES30.glGetError();
                if(status!=GLES30.GL_FRAMEBUFFER_COMPLETE||err!=0)throw new IllegalStateException("SSR framebuffer "+err);
                return true;
            }catch(Exception e){
                restorePreviewDepth();deleteSsrTargets();ssrUnavailable=true;
                android.util.Log.w("ZAMER_PT","SSR fallback",e);return false;
            }finally{GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);}
        }
        private void deleteScreenGi(){
            if(screenGiGuide!=0&&aaFbos[0]!=0){
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaFbos[0]);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT3,GLES30.GL_TEXTURE_2D,0,0);
                GLES30.glDrawBuffers(1,new int[]{GLES30.GL_COLOR_ATTACHMENT0},0);
            }
            GLES30.glDeleteTextures(6,new int[]{screenGiGuide,screenGiGatherTex,screenGiColor,screenGiHistoryTex,screenGiMeta,screenGiHistoryMeta},0);
            GLES30.glDeleteFramebuffers(3,new int[]{screenGiGatherFbo,screenGiColorFbo,screenGiHistoryFbo},0);
            screenGiHistoryTex=screenGiHistoryFbo=screenGiSamples=screenGiMeta=screenGiHistoryMeta=screenGiPhase=0;screenGiTime=0;screenGiTracking=false;
            screenGiGuide=screenGiGatherTex=screenGiGatherFbo=screenGiColor=screenGiColorFbo=screenGiW=screenGiH=0;
            screenGiActive=false;
        }
        private void previewDrawBuffers(){
            if(screenGiActive)GLES30.glDrawBuffers(4,new int[]{GLES30.GL_COLOR_ATTACHMENT0,ssrActive?GLES30.GL_COLOR_ATTACHMENT1:GLES30.GL_NONE,ssrActive?GLES30.GL_COLOR_ATTACHMENT2:GLES30.GL_NONE,GLES30.GL_COLOR_ATTACHMENT3},0);
            else if(ssrActive)GLES30.glDrawBuffers(3,new int[]{GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_COLOR_ATTACHMENT1,GLES30.GL_COLOR_ATTACHMENT2},0);
            else if(aaActive)GLES30.glDrawBuffers(1,new int[]{GLES30.GL_COLOR_ATTACHMENT0},0);
        }
        private int attachGiMeta(int fbo){
            int[] meta=colorTarget(screenGiW,screenGiH,true);
            if(meta==null)throw new IllegalStateException("GI geometry history");
            GLES30.glDeleteFramebuffers(1,new int[]{meta[1]},0);
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fbo);
            GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT1,GLES30.GL_TEXTURE_2D,meta[0],0);
            GLES30.glDrawBuffers(2,new int[]{GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_COLOR_ATTACHMENT1},0);
            int status=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER),err=GLES30.glGetError();
            if(status!=GLES30.GL_FRAMEBUFFER_COMPLETE||err!=0){
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT1,GLES30.GL_TEXTURE_2D,0,0);
                GLES30.glDrawBuffers(1,new int[]{GLES30.GL_COLOR_ATTACHMENT0},0);
                GLES30.glDeleteTextures(1,new int[]{meta[0]},0);
                throw new IllegalStateException("GI geometry framebuffer "+err);
            }
            return meta[0];
        }
        private boolean ensureScreenGi(){
            boolean allowed=effectiveScreenGi()&&!screenGiUnavailable&&screenGiGatherProgram!=0&&screenGiCompositeProgram!=0
                &&aaActive&&aaHdr&&cachedAoActive&&(projectMode||(gameMaterials>=6&&(useHd()||useReference())&&(usePhotoEnvironment()?photoGi:giVolume)!=0));
            if(!allowed){
                if(screenGiGuide!=0)deleteScreenGi();
                return false;
            }
            if(screenGiGuide!=0)return true;
            try{
                screenGiGuide=ssrTexture(GLES30.GL_RGBA8,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE);
                screenGiW=Math.max(1,(aaW+1)/2);screenGiH=Math.max(1,(aaH+1)/2);
                int[] gather=colorTarget(screenGiW,screenGiH,true);
                if(gather==null)throw new IllegalStateException("GI gather");
                screenGiGatherTex=gather[0];screenGiGatherFbo=gather[1];
                int[] history=colorTarget(screenGiW,screenGiH,true);
                if(history==null)throw new IllegalStateException("GI history");
                screenGiHistoryTex=history[0];screenGiHistoryFbo=history[1];
                screenGiMeta=attachGiMeta(screenGiGatherFbo);
                screenGiHistoryMeta=attachGiMeta(screenGiHistoryFbo);
                screenGiSamples=screenGiPhase=0;
                int[] out=colorTarget(aaW,aaH,true);
                if(out==null)throw new IllegalStateException("GI composite");
                screenGiColor=out[0];screenGiColorFbo=out[1];
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,screenGiColor);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaFbos[0]);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT3,GLES30.GL_TEXTURE_2D,screenGiGuide,0);
                GLES30.glDrawBuffers(4,new int[]{GLES30.GL_COLOR_ATTACHMENT0,ssrActive?GLES30.GL_COLOR_ATTACHMENT1:GLES30.GL_NONE,ssrActive?GLES30.GL_COLOR_ATTACHMENT2:GLES30.GL_NONE,GLES30.GL_COLOR_ATTACHMENT3},0);
                int status=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER),err=GLES30.glGetError();
                if(status!=GLES30.GL_FRAMEBUFFER_COMPLETE||err!=0)throw new IllegalStateException("GI framebuffer "+err);
                return true;
            }catch(Exception e){
                deleteScreenGi();screenGiUnavailable=true;
                android.util.Log.w("ZAMER_PT","SSGI fallback",e);return false;
            }
        }
        private int resolveScreenGi(int src,float jx,float jy){
            int key=taaSceneKey();
            long now=System.nanoTime();
            boolean moved=yaw!=screenGiYaw||pitch!=screenGiPitch||walk.x!=giEyeX||walk.z!=giEyeZ;
            boolean sameScene=key==screenGiKey&&now-screenGiTime<=500000000L;
            boolean history=screenGiSamples>0&&sameScene&&
                Math.abs(yaw-screenGiYaw)<.20f&&Math.abs(pitch-screenGiPitch)<.20f&&
                (moved||aoGeneration==screenGiGeneration);
            if(!history){screenGiSamples=screenGiPhase=0;}
            int prior=screenGiSamples;
            screenGiTracking=history&&moved;
            boolean update=moved||screenGiSamples<8;
            if(update){
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,screenGiGatherFbo);
            GLES30.glViewport(0,0,screenGiW,screenGiH);
            GLES30.glUseProgram(screenGiGatherProgram);
            bind(screenGiGatherProgram,"image",aaTextures[0]);
            bindUnit(screenGiGatherProgram,"depthMap",aoTex,1);
            bindUnit(screenGiGatherProgram,"normalMap",aoGeometryTex,2);
            bindUnit(screenGiGatherProgram,"guide",screenGiGuide,3);
            bindUnit(screenGiGatherProgram,"history",screenGiHistoryTex,4);
            GLES30.glUniform1i(loc(screenGiGatherProgram,"samples"),history?prior:0);
            GLES30.glUniform1i(loc(screenGiGatherProgram,"tracking"),screenGiTracking?1:0);
            GLES30.glUniform1i(loc(screenGiGatherProgram,"phase"),screenGiPhase);
            GLES30.glUniform1i(loc(screenGiGatherProgram,"motionBudget"),(walkReduced||(projectMode&&(moving||touchActive)))?1:0);
            GLES30.glUniform2f(loc(screenGiGatherProgram,"previousAngles"),screenGiYaw,screenGiPitch);
            bindUnit(screenGiGatherProgram,"historyMeta",screenGiHistoryMeta,5);
            GLES30.glUniform2f(loc(screenGiGatherProgram,"size"),screenGiW,screenGiH);
            eyeUniform(screenGiGatherProgram);GLES30.glUniform3f(loc(screenGiGatherProgram,"previousEye"),giEyeX,WalkCamera.HEIGHT,giEyeZ);
            GLES30.glUniform2f(loc(screenGiGatherProgram,"angles"),yaw,pitch);
            GLES30.glUniform1f(loc(screenGiGatherProgram,"aspect"),(float)screenW/screenH);
            GLES30.glUniform2f(loc(screenGiGatherProgram,"jitter"),jx,jy);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,screenGiColorFbo);
            GLES30.glViewport(0,0,aaW,aaH);
            GLES30.glUseProgram(screenGiCompositeProgram);
            bind(screenGiCompositeProgram,"image",src);
            bindUnit(screenGiCompositeProgram,"gatherMap",update?screenGiGatherTex:screenGiHistoryTex,1);
            bindUnit(screenGiCompositeProgram,"depthMap",aoTex,2);
            bindUnit(screenGiCompositeProgram,"normalMap",aoGeometryTex,3);
            bindUnit(screenGiCompositeProgram,"guide",screenGiGuide,4);
            GLES30.glUniform2f(loc(screenGiCompositeProgram,"jitter"),jx,jy);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            int err=GLES30.glGetError();
            if(err!=0){deleteScreenGi();screenGiUnavailable=true;taaValid=false;return src;}
            if(update){
                int t=screenGiHistoryTex;screenGiHistoryTex=screenGiGatherTex;screenGiGatherTex=t;
                t=screenGiHistoryFbo;screenGiHistoryFbo=screenGiGatherFbo;screenGiGatherFbo=t;
                t=screenGiHistoryMeta;screenGiHistoryMeta=screenGiMeta;screenGiMeta=t;
                screenGiSamples=moved?1:Math.min(8,screenGiSamples+1);
                screenGiPhase=(screenGiPhase+1)%8;
            }
            screenGiKey=key;screenGiGeneration=aoGeneration;screenGiTime=now;
            screenGiYaw=yaw;screenGiPitch=pitch;giEyeX=walk.x;giEyeZ=walk.z;
            return screenGiColor;
        }
        private void deleteHalfSsr(){
            GLES30.glDeleteTextures(1,new int[]{ssrHalfTex},0);
            GLES30.glDeleteFramebuffers(1,new int[]{ssrHalfFbo},0);
            ssrHalfTex=ssrHalfFbo=ssrHalfW=ssrHalfH=0;ssrHalfActive=false;
        }
        private boolean ensureHalfSsr(){
            if(!ssrHalf||ssrHalfUnavailable||ssrCompositeProgram==0){
                if(ssrHalfTex!=0)deleteHalfSsr();
                return false;
            }
            if(ssrHalfFbo!=0)return true;
            int w=(aaW+1)/2,h=(aaH+1)/2;
            int[] target=colorTarget(w,h,true);
            if(target==null){ssrHalfUnavailable=true;return false;}
            ssrHalfTex=target[0];ssrHalfFbo=target[1];ssrHalfW=w;ssrHalfH=h;
            return true;
        }
        private int resolveSsr(float jx,float jy,int scene){
            ssrHalfActive=ensureHalfSsr();
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,ssrHalfActive?ssrHalfFbo:ssrFbo);
            GLES30.glViewport(0,0,ssrHalfActive?ssrHalfW:aaW,ssrHalfActive?ssrHalfH:aaH);
            GLES30.glDisable(GLES30.GL_DEPTH_TEST);
            GLES30.glUseProgram(ssrProgram);bind(ssrProgram,"image",aaTextures[0]);
            bindUnit(ssrProgram,"depthMap",ssrDepth,1);
            bindUnit(ssrProgram,"normalMap",ssrNormal,2);
            bindUnit(ssrProgram,"responseMap",ssrResponse,3);
            bindReferenceMap(ssrProgram,"reflectionMap",activeReflection(),4);
                GLES30.glUniform1i(loc(ssrProgram,"reflectionCombinedMode"),reflectionCombinedMode);
            eyeUniform(ssrProgram);GLES30.glUniform1f(loc(ssrProgram,"yaw"),yaw);
            GLES30.glUniform1f(loc(ssrProgram,"pitch"),pitch);
            GLES30.glUniform1f(loc(ssrProgram,"aspect"),(float)screenW/screenH);
            GLES30.glUniform2f(loc(ssrProgram,"jitterNdc"),jx,jy);
            GLES30.glUniform1i(loc(ssrProgram,"reflectionScene"),scene);
            GLES30.glUniform1i(loc(ssrProgram,"lampOn"),lamp?1:0);
                GLES30.glUniform1f(loc(ssrProgram,"dayScale"),dayScale());
            GLES30.glUniform1i(loc(ssrProgram,"deltaOnly"),ssrHalfActive?1:0);
            GLES30.glUniform1i(loc(ssrProgram,"motionBudget"),(walkReduced||(projectMode&&(moving||touchActive)))?1:0);
            GLES30.glUniform2f(loc(ssrProgram,"resolveSize"),ssrHalfActive?ssrHalfW:aaW,ssrHalfActive?ssrHalfH:aaH);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            int err=GLES30.glGetError();
            if(err==0&&ssrHalfActive){
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,ssrFbo);
                GLES30.glViewport(0,0,aaW,aaH);
                GLES30.glUseProgram(ssrCompositeProgram);
                bind(ssrCompositeProgram,"image",aaTextures[0]);
                bindUnit(ssrCompositeProgram,"deltaImage",ssrHalfTex,1);
                bindUnit(ssrCompositeProgram,"depthMap",ssrDepth,2);
                bindUnit(ssrCompositeProgram,"normalMap",ssrNormal,3);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                err=GLES30.glGetError();
            }
            if(err!=0&&ssrHalfActive){
                deleteHalfSsr();ssrHalfUnavailable=true;taaValid=false;
                return resolveSsr(jx,jy,scene);
            }
            if(err!=0){ssrUnavailable=true;ssrActive=false;aaSamples=aaPhase=0;return aaTextures[0];}
            return ssrColor;
        }
        private void deleteBloomTargets(){
            GLES30.glDeleteTextures(2,bloomTex,0);GLES30.glDeleteFramebuffers(2,bloomFbo,0);
            bloomTex=new int[2];bloomFbo=new int[2];bloomW=bloomH=0;cameraBloomActive=false;bloomTime=0;
        }
        private void deleteExposureTargets(){
            GLES30.glDeleteTextures(2,exposureTex,0);GLES30.glDeleteFramebuffers(2,exposureFbo,0);
            exposureTex=new int[2];exposureFbo=new int[2];exposureIndex=0;exposureValid=false;cameraTime=0;
        }
        private boolean ensureExposureTargets(){
            if(exposureTex[0]!=0&&exposureTex[1]!=0)return true;
            deleteExposureTargets();
            for(int i=0;i<2;i++){
                int[] t=colorTarget(1,1,true);
                if(t==null){deleteExposureTargets();return false;}
                exposureTex[i]=t[0];exposureFbo[i]=t[1];
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,exposureFbo[i]);
                GLES30.glClearBufferfv(GLES30.GL_COLOR,0,new float[]{1,0,0,1},0);
            }
            return true;
        }
        private boolean ensureBloomTargets(){
            int w=Math.max(1,(aaW+3)/4),h=Math.max(1,(aaH+3)/4);
            if(bloomTex[0]!=0&&bloomTex[1]!=0&&bloomW==w&&bloomH==h)return true;
            deleteBloomTargets();
            for(int i=0;i<2;i++){
                int[] t=colorTarget(w,h,true);
                if(t==null){deleteBloomTargets();return false;}
                bloomTex[i]=t[0];bloomFbo[i]=t[1];
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,bloomTex[i]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
            }
            bloomW=w;bloomH=h;
            return true;
        }
        private void cameraEffects(int src){
            cameraReuseSkipped=0;
            cameraAutoActive=cameraBloomActive=false;
            int activeCamera=effectiveCamera();
            if(!aaHdr||activeCamera==0||cameraUnavailable){
                if(bloomTex[0]!=0)deleteBloomTargets();
                if(exposureTex[0]!=0)deleteExposureTargets();
                return;
            }
            boolean auto=activeCamera==1||activeCamera==3;
            boolean bloom=activeCamera==2||activeCamera==3;
            if(!auto&&exposureTex[0]!=0)deleteExposureTargets();
            if(!bloom&&bloomTex[0]!=0)deleteBloomTargets();
            long now=System.nanoTime();
            int key=(((taaSceneKey()*4+activeCamera)*4+hdrMode)*2+(photographicTone?1:0))*4+fxStage();
            boolean stationary=cameraReuseValid&&key==cameraReuseKey&&!moving&&!touchActive
                &&yaw==cameraReuseYaw&&pitch==cameraReusePitch&&walk.x==cameraReuseX&&walk.z==cameraReuseZ;
            boolean reuse=mode==1&&autoEffects; // preserve the full reference profile
            try{
                if(auto){
                    if(!ensureExposureTargets())throw new IllegalStateException("Exposure framebuffer");
                    if(CameraReuse.refresh(reuse,exposureValid&&cameraTime!=0,stationary,now-cameraTime)){
                    float dt=CameraReuse.elapsedSeconds(now,cameraTime);
                    int dst=1-exposureIndex;
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,exposureFbo[dst]);GLES30.glViewport(0,0,1,1);
                    GLES30.glUseProgram(exposureProgram);
                    bind(exposureProgram,"image",src);
                    bindUnit(exposureProgram,"previous",exposureTex[exposureIndex],1);
                    GLES30.glUniform1f(loc(exposureProgram,"dt"),dt);
                    GLES30.glUniform1i(loc(exposureProgram,"valid"),exposureValid?1:0);
                    GLES30.glUniform1i(loc(exposureProgram,"photographic"),photographicTone?1:0);
                    GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                    exposureIndex=dst;exposureValid=true;cameraTime=now;
                    }else cameraReuseSkipped++;
                    cameraAutoActive=true;
                }else{exposureValid=false;cameraTime=0;}
                if(bloom){
                    if(!ensureBloomTargets())throw new IllegalStateException("Bloom framebuffer");
                    if(CameraReuse.refresh(reuse,bloomTime!=0,stationary,now-bloomTime)){
                    for(int pass=0;pass<3;pass++){
                        int dst=pass%2;
                        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,bloomFbo[dst]);
                        GLES30.glViewport(0,0,bloomW,bloomH);
                        GLES30.glUseProgram(bloomProgram);
                        bind(bloomProgram,"image",pass==0?src:bloomTex[1-dst]);
                        bindUnit(bloomProgram,"autoExposure",cameraAutoActive?exposureTex[exposureIndex]:0,1);
                        GLES30.glUniform2f(loc(bloomProgram,"size"),bloomW,bloomH);
                        GLES30.glUniform1i(loc(bloomProgram,"passIndex"),pass);
                        GLES30.glUniform1i(loc(bloomProgram,"autoEnabled"),cameraAutoActive?1:0);
                        GLES30.glUniform1f(loc(bloomProgram,"evBias"),hdrMode==2?2f:hdrMode==3?.5f:1f);
                        GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                    }
                    bloomTime=now;
                    }else cameraReuseSkipped+=3;
                    cameraBloomActive=true;
                }
                cameraReuseKey=key;cameraReuseYaw=yaw;cameraReusePitch=pitch;
                cameraReuseX=walk.x;cameraReuseZ=walk.z;cameraReuseValid=true;
                int err=GLES30.glGetError();
                if(err!=0)throw new IllegalStateException("Camera GL "+err);
            }catch(Exception e){
                cameraUnavailable=true;cameraAutoActive=cameraBloomActive=false;
                deleteBloomTargets();deleteExposureTargets();
                android.util.Log.w("ZAMER_PT","Camera effects fallback",e);
            }
        }
        private void deleteTaaTargets(){
            GLES30.glDeleteTextures(2,new int[]{taaDepth,taaPreviousDepth},0);
            taaDepth=taaPreviousDepth=taaPhase=0;
            taaValid=taaActive=false;taaLastFrame=0;
        }
        private boolean ensureTaaTargets(){
            if(!aaActive||!taaRequested||taaUnavailable||taaProgram==0)return false;
            try{
                // SSR already owns the current depth attachment. TAA needs
                // only its previous-frame depth in that configuration.
                if(!ssrActive&&taaDepth==0)taaDepth=ssrTexture(GLES30.GL_DEPTH_COMPONENT24,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT);
                if(taaPreviousDepth!=0)return true;
                // Both depth textures have the same renderable format. The
                // camera FBO validates the current attachment before drawing.
                taaPreviousDepth=ssrTexture(GLES30.GL_DEPTH_COMPONENT24,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT);
                taaValid=false;return true;
            }catch(Exception e){
                deleteTaaTargets();taaUnavailable=true;
                android.util.Log.w("ZAMER_PT","TAA fallback",e);return false;
            }finally{GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);}
        }
        private int taaSceneKey(){
            int key=gameMaterials;
            key=key*4+(useReference()?3:useHd()?2:meshMode?1:0);
            key=key*3+lightingMode;
            key=key*2+(usePhotoEnvironment()?1:0);
            key=key*2+(ssrActive?1:0);
            key=key*4+effectiveAo();key=key*2+(fastGi()?1:0);key=key*2+(cachedAoActive?1:0);key=key*2+(screenGiActive?1:0);
            key=key*3+effectiveShadow();key=key*2+(giVisibilityActive?1:0);
            key=key*2+(walkReduced&&effectiveShadow()==2?1:0);
            key=key*3+(glassActive?glassMode:0);
            key=key*2+(ssrHalfActive?1:0);
            return key;
        }
        private int resolveTaa(int src,float jx,float jy){
            int key=taaSceneKey();
            long now=System.nanoTime();
            boolean history=taaValid&&key==taaKey&&now-taaLastFrame<500000000L
                &&WalkCamera.angleDistance(yaw,taaYaw)<.30f&&Math.abs(pitch-taaPitch)<.30f;
            int dst=aaCurrent==1?2:1;
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaFbos[dst]);
            GLES30.glViewport(0,0,aaW,aaH);
            GLES30.glUseProgram(taaProgram);
            bind(taaProgram,"image",src);
            bindUnit(taaProgram,"history",aaTextures[aaCurrent],1);
            bindUnit(taaProgram,"depthNow",ssrActive?ssrDepth:taaDepth,2);
            bindUnit(taaProgram,"depthPrevious",taaPreviousDepth,3);
            eyeUniform(taaProgram);GLES30.glUniform3f(loc(taaProgram,"previousEye"),taaEyeX,WalkCamera.HEIGHT,taaEyeZ);
            GLES30.glUniform2f(loc(taaProgram,"angles"),yaw,pitch);
            GLES30.glUniform2f(loc(taaProgram,"previousAngles"),taaYaw,taaPitch);
            GLES30.glUniform2f(loc(taaProgram,"jitter"),jx,jy);
            GLES30.glUniform2f(loc(taaProgram,"previousJitter"),taaJx,taaJy);
            GLES30.glUniform1f(loc(taaProgram,"aspect"),(float)screenW/screenH);
            GLES30.glUniform1i(loc(taaProgram,"valid"),history?1:0);
            GLES30.glUniform1i(loc(taaProgram,"linearHDR"),aaHdr?1:0);
            GLES30.glUniform1i(loc(taaProgram,"advanced"),taaAdvanced?1:0);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            int err=GLES30.glGetError();
            if(err!=0){
                taaValid=taaActive=false;taaUnavailable=true;
                android.util.Log.w("ZAMER_PT","TAA resolve fallback "+err);
                return src;
            }
            // P85: exchange depth ownership after the final depth consumer.
            // Next frame attaches the spare depth texture before clearing.
            // The previous image is retained exactly, without a GPU copy.
            int previous=taaPreviousDepth;
            if(ssrActive){taaPreviousDepth=ssrDepth;ssrDepth=previous;}
            else{taaPreviousDepth=taaDepth;taaDepth=previous;}
            aaCurrent=dst;taaValid=true;taaKey=key;taaLastFrame=now;
            taaYaw=yaw;taaPitch=pitch;taaJx=jx;taaJy=jy;taaEyeX=walk.x;taaEyeZ=walk.z;
            taaPhase=(taaPhase+1)%8;
            return aaTextures[dst];
        }
        private void deleteVolumeTarget(){
            GLES30.glDeleteTextures(1,new int[]{volumeTex},0);
            GLES30.glDeleteFramebuffers(1,new int[]{volumeFbo},0);
            volumeTex=volumeFbo=volumeW=volumeH=0;volumeKey=-1;volumeActive=false;
        }
        private void updateVolume(boolean depthReady,boolean atlasReady,int shadowKey){
            volumeActive=false;
            int activeVolume=effectiveVolume();
            if(!aaActive||!aaHdr||activeVolume==0||volumeUnavailable||volumeProgram==0||!depthReady||!atlasReady){
                if(volumeTex!=0)deleteVolumeTarget();
                return;
            }
            int w=Math.max(1,(aaW+3)/4),h=Math.max(1,(aaH+3)/4);
            boolean photo=usePhotoEnvironment();
            int key=((shadowKey*2+(photo?1:0))*3+activeVolume)*3+lightingMode;
            if(volumeTex!=0&&volumeW==w&&volumeH==h&&volumeKey==key&&volumeYaw==yaw&&volumePitch==pitch){
                volumeActive=true;return;
            }
            try{
                if(volumeTex==0||volumeW!=w||volumeH!=h){
                    deleteVolumeTarget();
                    int[] target=colorTarget(w,h,true);
                    if(target==null)throw new IllegalStateException("Volume framebuffer");
                    volumeTex=target[0];volumeFbo=target[1];volumeW=w;volumeH=h;
                }
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,volumeFbo);
                GLES30.glViewport(0,0,w,h);
                GLES30.glDisable(GLES30.GL_DEPTH_TEST);
                GLES30.glUseProgram(volumeProgram);
                bind(volumeProgram,"depthMap",aoTex);
                bindUnit(volumeProgram,"shadowAtlas",shadowAtlasTex,1);
                GLES30.glUniform2f(loc(volumeProgram,"size"),w,h);
                eyeUniform(volumeProgram);GLES30.glUniform2f(loc(volumeProgram,"angles"),yaw,pitch);
                GLES30.glUniform1f(loc(volumeProgram,"aspect"),(float)screenW/screenH);
                GLES30.glUniform1i(loc(volumeProgram,"quality"),activeVolume);
                GLES30.glUniform3f(loc(volumeProgram,"daylight"),(photo?environmentDay[0]:6f)*dayScale(),(photo?environmentDay[1]:7f)*dayScale(),(photo?environmentDay[2]:8f)*dayScale());
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                int err=GLES30.glGetError();
                if(err!=0)throw new IllegalStateException("Volume GL "+err);
                volumeKey=key;volumeYaw=yaw;volumePitch=pitch;volumeActive=true;
            }catch(Exception e){
                deleteVolumeTarget();volumeUnavailable=true;
                android.util.Log.w("ZAMER_PT","Volume fallback",e);
            }
        }
        private void deleteGameUpscale(){
            GLES30.glDeleteTextures(2,new int[]{gameUpInput,gameUpOutput},0);
            GLES30.glDeleteFramebuffers(2,new int[]{gameUpInputFbo,gameUpOutputFbo},0);
            gameUpInput=gameUpInputFbo=gameUpOutput=gameUpOutputFbo=0;gameUpActive=false;
        }
        private boolean ensureGameUpscale(boolean direct,int activeUpscale){
            if(!GameUpscale.enabled(activeUpscale,aaW,aaH,screenW,screenH)||gameUpUnavailable||fsrEasu==0||activeUpscale==2&&fsrRcas==0){
                if(gameUpInput!=0||gameUpOutput!=0)deleteGameUpscale();
                return false;
            }
            if(direct&&gameUpInput!=0){
                GLES30.glDeleteTextures(1,new int[]{gameUpInput},0);
                GLES30.glDeleteFramebuffers(1,new int[]{gameUpInputFbo},0);
                gameUpInput=gameUpInputFbo=0;
            }
            if(!direct&&gameUpInput==0){
                int[] input=fsrTarget(aaW,aaH);
                if(input==null){gameUpUnavailable=true;return false;}
                gameUpInput=input[0];gameUpInputFbo=input[1];
            }
            if(activeUpscale==2&&gameUpOutput==0){
                int[] output=fsrTarget(screenW,screenH);
                if(output==null){deleteGameUpscale();gameUpUnavailable=true;return false;}
                gameUpOutput=output[0];gameUpOutputFbo=output[1];
            }else if(activeUpscale==1&&gameUpOutput!=0){
                GLES30.glDeleteTextures(1,new int[]{gameUpOutput},0);
                GLES30.glDeleteFramebuffers(1,new int[]{gameUpOutputFbo},0);
                gameUpOutput=gameUpOutputFbo=0;
            }
            return true;
        }
        private void presentPreview(boolean temporal,int src,float jx,float jy){
            GLES30.glDisable(GLES30.GL_DEPTH_TEST);
            if(taaActive){
                src=resolveTaa(src,jx,jy);aaSamples=aaPhase=0;
            }else if(temporal){
                taaValid=false;
                int dst=aaCurrent==1?2:1;
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaFbos[dst]);
                GLES30.glViewport(0,0,aaW,aaH);
                GLES30.glUseProgram(aaResolveProgram);
                bind(aaResolveProgram,"image",src);
                bindUnit(aaResolveProgram,"history",aaTextures[aaCurrent],1);
                GLES30.glUniform1f(loc(aaResolveProgram,"weight"),PreviewQuality.currentWeight(aaSamples));
                GLES30.glUniform1i(loc(aaResolveProgram,"linearHDR"),aaHdr?1:0);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                aaCurrent=dst;aaSamples=Math.min(8,aaSamples+1);aaPhase=(aaPhase+1)%8;
                src=aaTextures[aaCurrent];
            }else{aaSamples=aaPhase=0;taaValid=false;}
            stageProfiler.phase(6);
            cameraEffects(src);
            gameUpActive=false;
            int activeUpscale=GameUpscale.effective(gameUpscale,fxStage());
            boolean spatial=!taaActive&&!temporal&&previewQuality!=0;
            boolean direct=GameUpscale.directInput(aaHdr,spatial,cameraAutoActive,cameraBloomActive,volumeActive);
            if(ensureGameUpscale(direct,activeUpscale)){
                if(!direct)drawPreviewPresent(src,spatial,gameUpInputFbo,aaW,aaH);
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,activeUpscale==2?gameUpOutputFbo:0);
                GLES30.glViewport(0,0,screenW,screenH);
                GLES30.glUseProgram(fsrEasu);bind(fsrEasu,"image",direct?src:gameUpInput);
                GLES30.glUniform2f(loc(fsrEasu,"size"),screenW,screenH);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                if(activeUpscale==2){
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
                    GLES30.glUseProgram(fsrRcas);bind(fsrRcas,"image",gameUpOutput);
                    long rcasNow=System.nanoTime();
                    float target=GameUpscale.sharpnessStops(aaW,aaH,screenW,screenH,moving||touchActive||walkReduced);
                    if(gameRcasTime==0L||rcasNow-gameRcasTime>500000000L)gameRcasStops=target;
                    else gameRcasStops=GameUpscale.smoothStops(gameRcasStops,target,(rcasNow-gameRcasTime)*1e-9f);
                    gameRcasTime=rcasNow;
                    GLES30.glUniform1f(loc(fsrRcas,"sharpness"),gameRcasStops);
                    GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                }
                int err=GLES30.glGetError();
                if(err==0){gameUpActive=true;return;}
                deleteGameUpscale();gameUpUnavailable=true;
                android.util.Log.w("ZAMER_PT","Game upscale fallback "+err);
            }
            drawPreviewPresent(src,spatial,0,screenW,screenH);
        }
        private void drawPreviewPresent(int src,boolean spatial,int fbo,int w,int h){
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fbo);
            GLES30.glViewport(0,0,w,h);
            GLES30.glUseProgram(aaPresentProgram);bind(aaPresentProgram,"image",src);
            GLES30.glUniform2f(loc(aaPresentProgram,"outputSize"),w,h);
            GLES30.glUniform1i(loc(aaPresentProgram,"spatialAA"),spatial?1:0);
            GLES30.glUniform1i(loc(aaPresentProgram,"linearHDR"),aaHdr?1:0);
            GLES30.glUniform1i(loc(aaPresentProgram,"photographic"),photographicTone?1:0);
            GLES30.glUniform1f(loc(aaPresentProgram,"exposure"),hdrMode==2?2f:hdrMode==3?.5f:1f);
            GLES30.glUniform1i(loc(aaPresentProgram,"autoEnabled"),cameraAutoActive?1:0);
            GLES30.glUniform1i(loc(aaPresentProgram,"bloomEnabled"),cameraBloomActive?1:0);
            bindUnit(aaPresentProgram,"autoExposure",cameraAutoActive?exposureTex[exposureIndex]:0,1);
            bindUnit(aaPresentProgram,"bloomImage",cameraBloomActive?bloomTex[0]:0,2);
            GLES30.glUniform1i(loc(aaPresentProgram,"volumeEnabled"),volumeActive?1:0);
            bindUnit(aaPresentProgram,"volumeImage",volumeActive?volumeTex:0,3);
            bindUnit(aaPresentProgram,"volumeDepth",volumeActive?aoTex:0,4);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
        }
        private boolean lampShadowReadyLabel(){return lamp&&lampShadowProgram!=0&&lampShadowKey>=0&&atlasMesh==lampShadowKey;}
        private String previewMemoryLabel(){
            long bytes=GameProfile.previewBytes(aaW,aaH,aaHdr,aaTargetCount,aaDepth!=0,
                ssrFbo!=0,taaPreviousDepth!=0,bloomW,bloomH,volumeW,volumeH,exposureTex[0]!=0)+(long)ssrHalfW*ssrHalfH*8
                +GameUpscale.bytes(gameUpInput!=0,gameUpOutput!=0,aaW,aaH,screenW,screenH)+(aoCachedFbo!=0?(long)aoW*aoH*8:0)
                +(screenGiGuide!=0?(long)aaW*aaH*12+(long)screenGiW*screenGiH*32:0);
            bytes-=RenderMemory.sharedDepthSaving(aaW,aaH,taaPreviousDepth!=0,taaDepth!=0);
            long saved=RenderMemory.photoBytes(width,height,textures[0]==0,8)
                +RenderMemory.sharedDepthSaving(aaW,aaH,taaPreviousDepth!=0,taaDepth!=0);
            return String.format(java.util.Locale.US," · BUF ~%.1f MiB · P52 avoided ~%.1f MiB",bytes/1048576.0,saved/1048576.0)+String.format(java.util.Locale.US," · P85 depth blit avoided ~%.1f MiB/frame",RenderMemory.depthCopyAvoided(aaW,aaH,taaActive)/1048576.0);
        }
        // CPU GLES drivers can stall on the full-resolution multi-pass stack.
        // Keep the shared scene, editor material shader and orbit projection.
        private void drawSoftwarePlan(int p){
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
            GLES30.glViewport(0,0,screenW,screenH);
            GLES30.glDisable(GLES30.GL_CULL_FACE);
            GLES30.glDisable(GLES30.GL_BLEND);
            GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);
            GLES30.glDepthFunc(GLES30.GL_LEQUAL);
            GLES30.glDepthMask(true);
            GLES30.glClearColor(.18f,.15f,.14f,1f);
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT|GLES30.GL_DEPTH_BUFFER_BIT);
            GLES30.glUseProgram(p);eyeUniform(p);
            GLES30.glUniform1f(loc(p,"yaw"),yaw);
            GLES30.glUniform1f(loc(p,"pitch"),pitch);
            GLES30.glUniform1f(loc(p,"aspect"),(float)screenW/screenH);
            bindReferenceMap(p,"referenceBase",refBase,8);
            bindReferenceMap(p,"referenceNormal",refNormal,9);
            bindReferenceMap(p,"referenceOrm",refOrm,10);
            GLES30.glUniform1f(loc(p,"dayScale"),1f);
            drawGameGeometry();drawSheets(p);
            GLES30.glDisable(GLES30.GL_DEPTH_TEST);
        }
        private void drawPreview(){
            if(softwarePlanProgram!=0 && planView()){
                drawSoftwarePlan(softwarePlanProgram);
                return;
            }
            stageProfiler.phase(0);
            prepareCombinedReflection();
            int shadowKey=(meshMode?1:0)+(gameMaterials>=2?2:0)+(useHd()?4:0)+(useReference()?8:0);
            if(projectMode){if(!poseChanging&&dayScale()>.025f)updateProjectShadows();}
            else if(gameMaterials>=5)updateShadowAtlas(shadowKey);
            boolean atlasReady=gameMaterials>=5&&shadowAtlasTex!=0&&atlasMesh==shadowKey;
            if(!atlasReady&&shadowProgram!=0&&shadowMesh!=shadowKey){
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowFbo);
                GLES30.glViewport(0,0,1024,1024);
                GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
                GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDepthFunc(GLES30.GL_LESS);
                GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);
                GLES30.glUseProgram(shadowProgram);
                GLES30.glUniform3f(loc(shadowProgram,"lightOrigin"),gameMaterials>=2?.45f:0f,gameMaterials>=2?1.90f:1.55f,-2.11f);
                drawPreviewGeometry();
                shadowMesh=shadowKey;lampShadowKey=-1;
            }
            boolean lampShadowReady=lamp&&atlasReady&&lampShadowProgram!=0&&shadowFbo!=0;
            if(lampShadowReady&&lampShadowKey!=shadowKey){
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowFbo);
                GLES30.glViewport(0,0,1024,1024);GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
                GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDepthFunc(GLES30.GL_LESS);
                GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);GLES30.glUseProgram(lampShadowProgram);
                drawPreviewGeometry();shadowMesh=-1;
                if(GLES30.glGetError()==0)lampShadowKey=shadowKey;
                else{lampShadowProgram=0;lampShadowReady=false;}
            }
            stageProfiler.phase(1);
            if((effectiveAo()!=3||mode!=1)&&aoGeometryTex!=0)deleteCachedAo();
            boolean depthReady=!topView()&&!elevationView()&&(effectiveAo()!=2||effectiveVolume()!=0)&&aoDepth();
            boolean aoReady=effectiveAo()!=2&&depthReady;
            cachedAoActive=mode==1&&updateCachedAo(depthReady);
            horizonActive=aoReady&&(effectiveAo()==1||effectiveAo()==3);
            stageProfiler.phase(2);
            aaActive=ensurePreviewTargets();
            ssrActive=ensureSsrTargets();
            taaActive=!planView()&&ensureTaaTargets();
            if(!taaActive)taaValid=false;
            if(aaActive){
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaFbos[0]);
                if(ssrActive){
                    GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_TEXTURE_2D,ssrDepth,0);
                    // Detach before deleting the private current TAA depth.
                    if(taaDepth!=0){GLES30.glDeleteTextures(1,new int[]{taaDepth},0);taaDepth=0;}
                }else if(taaActive){
                    GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_TEXTURE_2D,taaDepth,0);
                }else{
                    GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_RENDERBUFFER,aaDepth);
                }
                if(taaActive){
                    int status=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER),err=GLES30.glGetError();
                    if(status!=GLES30.GL_FRAMEBUFFER_COMPLETE||err!=0){
                        taaActive=taaValid=false;taaUnavailable=true;
                        if(!ssrActive)GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_RENDERBUFFER,aaDepth);
                    }
                }
            }
            if(!taaActive&&taaPreviousDepth!=0)deleteTaaTargets();
            screenGiActive=ensureScreenGi();
            boolean temporal=aaActive&&previewQuality!=0&&!moving&&!touchActive;
            int drawW=aaActive?aaW:screenW,drawH=aaActive?aaH:screenH;
            int phase=taaActive?taaPhase:aaPhase;
            float jx=temporal||taaActive?2f*PreviewQuality.jitter(phase,2)/drawW:0f;
            float jy=temporal||taaActive?2f*PreviewQuality.jitter(phase,3)/drawH:0f;
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aaActive?aaFbos[0]:0);
            GLES30.glViewport(0,0,drawW,drawH);
            GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);
            GLES30.glDepthFunc(GLES30.GL_LESS);
            if(planView())GLES30.glClearColor(.035f,.028f,.023f,1);else GLES30.glClearColor(.55f,.65f,.73f,1);
            previewDrawBuffers();
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT|GLES30.GL_DEPTH_BUFFER_BIT);
            if(screenGiActive)GLES30.glClearBufferfv(GLES30.GL_COLOR,3,new float[]{0,0,0,0},0);
            if(ssrActive){
                GLES30.glClearBufferfv(GLES30.GL_COLOR,1,new float[]{0,0,0,0},0);
                GLES30.glClearBufferfv(GLES30.GL_COLOR,2,new float[]{0,0,0,0},0);
            }
            GLES30.glUseProgram(previewProgram);
            projectLights(previewProgram);
            GLES30.glUniform1i(loc(previewProgram,"projectShadowTiles"),projectMode?projectShadowTiles:0);
            GLES30.glUniform1i(loc(previewProgram,"ssrOutput"),ssrActive?1:0);
            GLES30.glUniform1i(loc(previewProgram,"giOutput"),screenGiActive?1:0);
            eyeUniform(previewProgram);GLES30.glUniform1f(loc(previewProgram,"yaw"),yaw);
            GLES30.glUniform1f(loc(previewProgram,"pitch"),pitch);
            GLES30.glUniform1f(loc(previewProgram,"aspect"),(float)screenW/screenH);
            GLES30.glUniform2f(loc(previewProgram,"jitterNdc"),jx,jy);
            GLES30.glUniform1i(loc(previewProgram,"lampOn"),lamp?1:0);
            GLES30.glUniform1i(loc(previewProgram,"lampShadowReady"),lampShadowReady?1:0);
            GLES30.glUniform1f(loc(previewProgram,"dayScale"),dayScale());
            GLES30.glUniform1i(loc(previewProgram,"gameMaterials"),gameMaterials);
            GLES30.glUniform1i(loc(previewProgram,"linearHDR"),aaActive&&aaHdr?1:0);
            boolean scan=gameMaterials>=9&&fabricScan!=0&&woodScan!=0;
            GLES30.glUniform1i(loc(previewProgram,"scanMaterials"),scan?1:0);
            GLES30.glUniform1i(loc(previewProgram,"mapsReady"),scan||fabricMap!=0&&woodMap!=0?1:0);
            bindUnit(previewProgram,"fabricMap",scan?fabricScan:fabricMap,4);
            bindUnit(previewProgram,"woodMap",scan?woodScan:woodMap,5);
            bindReferenceMap(previewProgram,"referenceBase",refBase,8);
            bindReferenceMap(previewProgram,"referenceNormal",refNormal,9);
            bindReferenceMap(previewProgram,"referenceOrm",refOrm,10);
            GLES30.glUniform1i(loc(previewProgram,"shadowEnabled"),shadowProgram!=0?1:0);
            GLES30.glUniform1i(loc(previewProgram,"atlasReady"),atlasReady?1:0);
            GLES30.glUniform1i(loc(previewProgram,"softWindow"),effectiveShadow());
            GLES30.glUniform1i(loc(previewProgram,"motionShadow"),(projectMode?(walkReduced||moving||touchActive||mode==2):(walkReduced&&effectiveShadow()==2))?1:0);
            bindUnit(previewProgram,"shadowAtlas",shadowAtlasTex,11);
            int giScene=useReference()?1:useHd()?0:-1;
            boolean photo=usePhotoEnvironment();
            int activeGi=photo?photoGi:giVolume;
            GLES30.glUniform3f(loc(previewProgram,"daylight"),(photo?environmentDay[0]:6f)*dayScale(),(photo?environmentDay[1]:7f)*dayScale(),(photo?environmentDay[2]:8f)*dayScale());
            GLES30.glUniform1i(loc(previewProgram,"giScene"),gameMaterials>=6&&activeGi!=0?giScene:-1);
            giVisibilityActive=giVisibilityRequested&&giVisibilityTex!=0&&gameMaterials>=6&&activeGi!=0&&giScene>=0;
            GLES30.glUniform1i(loc(previewProgram,"giVisibilityEnabled"),giVisibilityActive?1:0);
            GLES30.glUniform1i(loc(previewProgram,"giFast"),fastGi()?1:0);
            // Combined coefficients are valid only for the visibility-weighted
            // path, where the original sums both sources before clamping.
            int merged=photo?photoCombinedGi:combinedGi;
            combinedGiActive=gameMaterials>=15&&giVisibilityActive&&lamp&&lightingMode>=1&&lightingMode<=2&&merged!=0;
            GLES30.glUniform1i(loc(previewProgram,"giCombinedMode"),combinedGiActive?lightingMode:0);
            if(combinedGiActive)activeGi=merged;
            bindUnit(previewProgram,"giVisibilityMap",giVisibilityTex,0);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE12);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_3D,activeGi);
            GLES30.glUniform1i(loc(previewProgram,"giVolume"),12);
            GLES30.glUniform1i(loc(previewProgram,"reflectionScene"),gameMaterials>=7&&activeReflection()!=0?giScene:-1);
            bindReferenceMap(previewProgram,"reflectionMap",activeReflection(),13);
                GLES30.glUniform1i(loc(previewProgram,"reflectionCombinedMode"),reflectionCombinedMode);
            boolean roomPhoto=gameMaterials>=10&&roomScan!=0;
            GLES30.glUniform1i(loc(previewProgram,"roomScanReady"),roomPhoto?1:0);
            GLES30.glUniform1i(loc(previewProgram,"roomMapsReady"),roomPhoto||roomMaps!=0?1:0);
            bindReferenceMap(previewProgram,"roomMap",roomPhoto?roomScan:roomMaps,14);
            GLES30.glUniform1i(loc(previewProgram,"aoEnabled"),aoReady?1:0);
            GLES30.glUniform1i(loc(previewProgram,"aoMode"),effectiveAo());
            GLES30.glUniform2f(loc(previewProgram,"viewportSize"),drawW,drawH);
            bindUnit(previewProgram,"aoDepthMap",aoTex,6);
            GLES30.glUniform1i(loc(previewProgram,"cachedAoReady"),cachedAoActive?1:0);
            bindUnit(previewProgram,"cachedAoMap",cachedAoActive?aoCachedTex:0,15);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE7);GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,shadowTex);GLES30.glUniform1i(loc(previewProgram,"shadowMap"),7);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
            drawMirror(drawW,drawH,jx,jy,aoReady);
            drawCameraGeometry(jx,jy);
            if(ssrActive||screenGiActive)GLES30.glDrawBuffers(1,new int[]{GLES30.GL_COLOR_ATTACHMENT0},0);
            glassActive=false;
            if(gameMaterials>=5&&skyProgram!=0&&!planView()){
                glassActive=glassMode!=0&&gameMaterials>=7&&activeReflection()!=0&&giScene>=0;
                // Sky at the far plane, so opaque geometry stays in front of it.
                GLES30.glDepthFunc(GLES30.GL_LEQUAL);GLES30.glDepthMask(false);
                GLES30.glUseProgram(skyProgram);
                eyeUniform(skyProgram);GLES30.glUniform1f(loc(skyProgram,"yaw"),yaw);
                GLES30.glUniform1f(loc(skyProgram,"pitch"),pitch);
                GLES30.glUniform2f(loc(skyProgram,"viewportSize"),drawW,drawH);
                GLES30.glUniform2f(loc(skyProgram,"jitterNdc"),jx,jy);
                GLES30.glUniform1i(loc(skyProgram,"linearHDR"),aaActive&&aaHdr?1:0);
                GLES30.glUniform1i(loc(skyProgram,"photoEnvironment"),photo?1:0);
                bindUnit(skyProgram,"environmentMap",environmentTex,0);
                exterior(skyProgram,0);
                GLES30.glUniform1i(loc(skyProgram,"glassMode"),glassActive?glassMode:0);
                GLES30.glUniform1i(loc(skyProgram,"reflectionScene"),giScene);
                GLES30.glUniform1i(loc(skyProgram,"lampOn"),lamp?1:0);
                GLES30.glUniform1f(loc(skyProgram,"dayScale"),dayScale());
                GLES30.glUniform1f(loc(skyProgram,"aspect"),(float)screenW/screenH);
                bindReferenceMap(skyProgram,"reflectionMap",activeReflection(),1);
                GLES30.glUniform1i(loc(skyProgram,"reflectionCombinedMode"),reflectionCombinedMode);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                GLES30.glDepthMask(true);GLES30.glDepthFunc(GLES30.GL_LESS);
            }
            drawSheets(previewProgram);
            GLES30.glDisable(GLES30.GL_DEPTH_TEST);
            stageProfiler.phase(3);
            if(aaActive){
                boolean usedSsrDepth=ssrActive;
                int src=ssrActive?resolveSsr(jx,jy,giScene):aaTextures[0];
                if(screenGiActive)src=resolveScreenGi(src,jx,jy);
                // Only the frame where SSR actually failed used a depth
                // attachment inconsistent with the TAA resolver.
                if(taaActive&&usedSsrDepth&&!ssrActive){taaActive=taaValid=false;}
                stageProfiler.phase(4);
                updateVolume(depthReady,atlasReady,shadowKey);
                stageProfiler.phase(5);
                presentPreview(temporal,src,jx,jy);
            }
            else{aaSamples=aaPhase=0;taaActive=taaValid=false;cameraAutoActive=cameraBloomActive=volumeActive=gameUpActive=false;}
        }
        private void pollConvergence(){
            if(!queryPending)return;
            int[] value=new int[1];
            GLES30.glGetQueryObjectuiv(query,GLES30.GL_QUERY_RESULT_AVAILABLE,value,0);
            if(value[0]==0)return;
            GLES30.glGetQueryObjectuiv(query,GLES30.GL_QUERY_RESULT,value,0);
            queryPending=false;
            if(value[0]==0){earlyDone=true;tileY=0;}
        }
        private void probeConvergence(){
            if(convergeProgram==0||queryPending||earlyDone)return;
            if(query==0){int[] ids=new int[1];GLES30.glGenQueries(1,ids,0);query=ids[0];}
            if(query==0)return;
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fbos[1-current]);
            GLES30.glViewport(0,0,width,height);
            GLES30.glUseProgram(convergeProgram);bind(convergeProgram,"history",textures[current]);
            GLES30.glColorMask(false,false,false,false);
            GLES30.glBeginQuery(GLES30.GL_ANY_SAMPLES_PASSED,query);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
            GLES30.glEndQuery(GLES30.GL_ANY_SAMPLES_PASSED);
            GLES30.glColorMask(true,true,true,true);
            int err=GLES30.glGetError();
            if(err==GLES30.GL_NO_ERROR)queryPending=true;
            else{
                GLES30.glDeleteQueries(1,new int[]{query},0);query=0;
                convergeProgram=0;
                android.util.Log.w("ZAMER_PT","Convergence query disabled: "+err);
            }
        }
        @Override public void onDrawFrame(GL10 unused){
            if(failed||!initialized||width==0)return;
            try{
                smoothLook(false);tickWalk();
                poseChanging=projectMode&&projectScene!=null&&projectScene.actions.tick(projectBody[1],System.nanoTime(),projectView==1);
                if(poseChanging){
                    aoKey=-1;aaSamples=0;
                    screenGiSamples=0;taaValid=false;projectShadowTiles=0;invalidateCameraReuse();
                }
                boolean reduced=walkBudget.update(walkEnabled&&walkFxAuto&&mode==1,
                    walk.x,walk.z,yaw,pitch,System.nanoTime());
                long nowTravel=System.nanoTime();
                if(reduced||moving||touchActive||poseChanging)lastTravel=nowTravel;
                fastTravel=projectMode&&projectView==1&&nowTravel-lastTravel<550000000L;
                if(reduced!=walkReduced){
                    walkReduced=reduced;
                    // Keep the attachments alive; invalidate only the history
                    // that depends on the changed integration budget.
                    screenGiSamples=0;volumeKey=-1;
                }
                if(moving||touchActive||mode==1){
                    if(mode==1&&textures[0]!=0)releasePhotoTargets();
                    long frameStart=System.nanoTime();
                    if(mode==1&&lastGameFrame!=0){
                        double frameMs=(frameStart-lastGameFrame)/1e6;
                        frameStats.add(frameMs);
                        int priorTier=adaptivePreview.tier();
                        if(previewQuality==4&&!aaUnavailable&&(!projectMode||projectView!=1||fastTravel))adaptivePreview.observe(frameMs,autoEffects&&adaptiveEffects.stage()>=3,projectMode&&walkReduced);
                        boolean tierChanged=priorTier!=adaptivePreview.tier();
                        // Start a fresh effects measurement after reallocating
                        // resolution-dependent targets; avoid two changes at once.
                        if(tierChanged){adaptiveEffects.resetWindow();stageProfiler.invalidate();frameStats.reset();}
                        if(autoEffects&&!tierChanged){
                            int prior=adaptiveEffects.stage();
                            // Prefer dynamic resolution first. Fixed resolution
                            // intentionally keeps its requested pixel count.
                            adaptiveEffects.observe(frameMs,previewQuality!=4||adaptivePreview.tier()>=3||aaUnavailable);
                            if(prior!=adaptiveEffects.stage()){
                                stageProfiler.invalidate();frameStats.reset();taaValid=false;aaSamples=aaPhase=0;screenGiSamples=0;
                            }
                        }
                    }
                    lastGameFrame=frameStart;
                    gpuTimer.poll();
                    boolean stageSample=mode==1&&stageProfiler.beginFrame();
                    if(!stageSample)gpuTimer.begin();
                    try{drawPreview();}finally{stageProfiler.endFrame();gpuTimer.end();}
                    if(projectMode && openingCover!=null) revealProject();
                    long now=System.nanoTime();
                    if(lastPreviewReport==0||now-lastPreviewReport>2000000000L){lastPreviewReport=now;previewFrames=0;}
                    previewFrames++;
                    if(now-lastPreviewReport>=500000000L){
                        double fps=mode==1?frameStats.fps():Double.NaN;
                        if(!Double.isFinite(fps))fps=previewFrames*1e9/Math.max(1L,now-lastPreviewReport);
                        if(projectMode){
                            android.util.Log.i("ZamerPlan","P3203 "+frameStats.label()+" "+gpuTimer.label()+" "+stageProfiler.label()+
                                " draws="+projectScene.cameraCalls+" culled="+projectScene.cameraCulled+" travel="+fastTravel);
                        }
                        if(projectMode)report(String.format(java.util.Locale.US,"P91 project · REALTIME · %.1f FPS · %dx%d · %d tri",fps,aaActive?aaW:screenW,aaActive?aaH:screenH,triangleCount)+(screenGiActive?(screenGiTracking?" · PROJECT GI TRACK":" · PROJECT GI "+screenGiSamples+"/8"):(screenGiRequested?" · GI OFF/AUTO":""))+(ssrActive?(ssrHalfActive?" · PROJECT SSR HALF":" · PROJECT SSR FULL"):(ssrRequested?" · SSR OFF/AUTO":""))+(projectShadowFailed?" · WINDOW SHADOW FALLBACK":" · WINDOW SHADOW "+projectShadowTiles+"/"+(projectScene==null?0:projectScene.windowCount*2))+previewMemoryLabel()+frameStats.label()+gpuTimer.label()+stageProfiler.label());
                        else report(String.format(java.util.Locale.US,"%s · REALTIME · %.1f FPS · %dx%d · %s",gpu,fps,aaActive?aaW:screenW,aaActive?aaH:screenH,(useReference()?preview.refTriangles+" tri REF":useHd()?preview.hdTriangles+" tri HD":meshMode?triangleCount+" tri":"BOX")+(new String[]{" · PBR A"," · PBR P7"," · PBR P8"," · PBR P9",fabricMap!=0&&woodMap!=0?" · PBR P12":" · P12 FALLBACK",shadowAtlasTex!=0?" · PBR P15":" · P15 SHADOW FALLBACK",giVolume!=0&&(useHd()||useReference())?" · PBR P16 GI":" · P16 GI FALLBACK",reflectionTex!=0&&(useHd()||useReference())?" · PBR P17 REFL":" · P17 REFL FALLBACK",roomMaps!=0?" · PBR P21 ROOM":" · P21 ROOM FALLBACK",fabricScan!=0&&woodScan!=0?" · PBR P29 SCAN":" · P29 SCAN FALLBACK",roomScan!=0&&fabricScan!=0&&woodScan!=0?" · PBR P30 SCAN ROOM":" · P30 SCAN FALLBACK",roomScan!=0&&fabricScan!=0&&woodScan!=0?" · PBR P45 LAYERS":" · P45 PROC LAYERS",roomScan!=0&&fabricScan!=0&&woodScan!=0?" · PBR P46 MICRO":" · P46 PROC MICRO",roomScan!=0&&fabricScan!=0&&woodScan!=0?" · PBR P53 VARIATION":" · P53 PROC VARIATION",roomScan!=0&&fabricScan!=0&&woodScan!=0?" · PBR P61 SPARSE":" · P61 PROC SPARSE"," · PBR P63"," · PBR P64"," · PBR P68"," · PBR P75"}[gameMaterials])+(aaActive&&previewQuality!=0?(moving||touchActive?" · AA MOVE":" · AA "+aaSamples+"/8"):previewQuality!=0?" · AA FALLBACK":" · AA OFF")+(aaActive&&aaHdr?" · HDR FP16":hdrMode!=0?" · HDR FALLBACK":"")+(previewQuality==4?" · AUTO "+adaptivePreview.percent()+"%":"")+(ssrActive?(ssrHalfActive?" · SSR P35 HALF":" · SSR FULL"):ssrRequested?(effectiveSsr()?" · SSR FALLBACK":" · SSR AUTO PAUSE"):"")+(usePhotoEnvironment()?" · ENV P23":photoEnvironment?" · ENV FALLBACK":"")+(cameraAutoActive?" · AUTO EV":"")+(cameraBloomActive?" · BLOOM":"")+(cameraReuseSkipped>0?" · CAM P88 REUSE "+cameraReuseSkipped:" ")+(effectiveCamera()!=0&&!cameraAutoActive&&!cameraBloomActive?" · CAM FALLBACK":cameraMode!=effectiveCamera()?" · BLOOM AUTO PAUSE":"")+(cachedAoActive?" · AO P39 CACHE":horizonActive?" · AO H25":aoMode==1||aoMode==3?" · AO FALLBACK":aoMode==2?" · AO OFF":"")+(gameMaterials>=5&&shadowAtlasTex!=0?(effectiveShadow()==2?(walkReduced?" · SHADOW P73 MOVE":" · SHADOW P37"):effectiveShadow()==1?" · SHADOW P26":softWindow?" · SHADOW AUTO A":""):"")+" · ARCH P27 +"+(preview.detailCount/3)+" tri"+(taaActive?(taaAdvanced?" · TAA P54":" · TAA P31"):taaRequested?" · TAA FALLBACK":"")+(volumeActive?(volumeMode==1?" · VOL LOW":" · VOL HIGH"):volumeMode!=0?(effectiveVolume()!=0?" · VOL FALLBACK":" · VOL AUTO PAUSE"):"")+(glassActive?(glassMode==1?" · GLASS CLEAR":" · GLASS DOUBLE"):glassMode!=0?" · GLASS FALLBACK":"")+(gameUpActive?(GameUpscale.effective(gameUpscale,fxStage())==2?" · FSR P70 EASU+RCAS":" · FSR P36 EASU"):gameUpscale!=0&&aaActive&&aaW<screenW?(GameUpscale.effective(gameUpscale,fxStage())==0?" · UPSCALE P84 SINGLE":" · UPSCALE FALLBACK"):"")+(astcMaps>0?String.format(java.util.Locale.US," · ASTC %d/6 −%.1f MiB",astcMaps,astcSaved/1048576.0):" · TEX RGBA8")+(screenGiActive?(screenGiTracking?" · GI P42 TRACK":" · GI P42 "+screenGiSamples+"/8"):screenGiRequested?(effectiveScreenGi()?" · GI BAKED FALLBACK":" · GI AUTO PAUSE"):"")+(autoEffects&&mode==1?" · FX AUTO "+fxStage()+"/3":"")+(fastGi()?" · GI 4 PROBES · LIGHT 2x · REFL P86":"")+(giVisibilityActive?(combinedGiActive?" · GI VIS P63 MERGED":" · GI VIS P44"):giVisibilityRequested?" · GI VIS FALLBACK":"")+(aaHdr?(photographicTone?" · TONE P71":" · TONE A"):"")+(lightingMode==2?" · EVENING":lightingMode==1?" · MIXED":" · DAY")+(lampShadowReadyLabel()?" · LAMP SHADOW P51":"")+(walkEnabled?String.format(java.util.Locale.US," · WALK %.2f/%.2f %s",walk.x,walk.z,walkReduced?"P60 MOVE":"FULL"):"")+(reflectionCombinedMode>0?" · REFL P64 MERGED":"")+(meshMode?" · CULL "+preview.culledTriangles+" tri / "+preview.drawCalls+" draws"+(depthReadyLabel()?" · AO CULL "+aoCulledTriangles:" "):"")+previewMemoryLabel()+frameStats.label()+gpuTimer.label()+stageProfiler.label()));
                        lastPreviewReport=now;previewFrames=0;
                    }
                    if(mode==1)surface.requestRender();
                    return;
                }
                lastGameFrame=0;adaptivePreview.resetWindow();adaptiveEffects.resetWindow();
                // Preserve realtime targets until the first completed sample.
                if(!projectMode||index>0){if(aaTextures[0]!=0)deletePreviewTargets();if(aoGeometryTex!=0)deleteCachedAo();}
                photoTraceTimer.poll();
                ensurePhotoTargets();
                int limit=precision==0?requestedSamples:Math.min(requestedSamples,48);
                boolean cached=ensureCache();
                if(projectMode&&paused&&(index==0||cached&&!cacheReady)){
                    drawPreview();report("Фото · пауза");return;
                }
                if(cached&&!cacheReady){
                    buildCacheStripe();
                    drawPreview();
                    if(projectMode)report("Кэш геометрии "+Math.min(100,cacheY*100/height)+"% · "+width+"×"+height);
                    else report(gpu+" · Кэш геометрии "+Math.min(100,cacheY*100/height)+"%");
                    surface.requestRender();return;
                }
                boolean adapt=adaptive&&precision==0;
                if(adapt)pollConvergence();
                int batch=Math.min(limit-index,projectMode?(index<2?1:index<12?2:4):mode==2?4:2);
                if(!earlyDone&&(index==0||(!paused&&index<limit))){
                    int next=1-current;
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fbos[next]);
                    GLES30.glViewport(0,0,width,height);
                    GLES30.glUseProgram(trace);
                    bind(trace,"history",textures[current]);
                    sceneUniforms(trace);
                    projectLights(trace);
                    GLES30.glUniform1i(loc(trace,"batchCount"),batch);
                    GLES30.glUniform1i(loc(trace,"adaptiveSampling"),adapt?1:0);
                    GLES30.glUniform1i(loc(trace,"usePrimaryCache"),cached?1:0);
                    GLES30.glUniform1i(loc(trace,"hybridEdgeAA"),cached&&(hybridReady||projectMode)?1:0);
                    if(cached){
                        bindUnit(trace,"primaryDepth",cacheTextures[0],3);
                        bindUnit(trace,"primaryNormal",cacheTextures[1],4);
                        bindUnit(trace,"primaryGeometric",cacheTextures[2],5);
                        bindUnit(trace,"primaryAlbedo",cacheTextures[3],6);
                    }else{
                        bindUnit(trace,"primaryDepth",textures[current],3);
                        bindUnit(trace,"primaryNormal",textures[current],4);
                        bindUnit(trace,"primaryGeometric",textures[current],5);
                        bindUnit(trace,"primaryAlbedo",textures[current],6);
                    }
                    GLES30.glUniform1i(loc(trace,"sampleIndex"),index);
                    GLES30.glUniform1i(loc(trace,"bounceLimit"),projectMode?(requestedSamples>=64?4:requestedSamples<=12?2:3):4);
                    GLES30.glUniform1i(loc(trace,"photoPbr"),projectMode?Math.max(2,photoMaterialMode):photoMaterialMode);
                    // Reuse the same resident textures as REALTIME, no extra allocation.
                    boolean scanned=fabricScan!=0&&woodScan!=0;
                    boolean scannedRoom=roomScan!=0;
                    int fabric=scanned?fabricScan:fabricMap,wood=scanned?woodScan:woodMap,room=scannedRoom?roomScan:roomMaps;
                    GLES30.glUniform1i(loc(trace,"photoMapsReady"),fabric!=0&&wood!=0?1:0);
                    GLES30.glUniform1i(loc(trace,"photoScanned"),scanned?1:0);
                    GLES30.glUniform1i(loc(trace,"photoRoomReady"),room!=0?1:0);
                    GLES30.glUniform1i(loc(trace,"photoRoomScanned"),scannedRoom?1:0);
                    bindUnit(trace,"photoFabric",fabric,7);
                    bindUnit(trace,"photoWood",wood,8);
                    bindReferenceMap(trace,"photoRoom",room,9);
                    GLES30.glUniform1i(loc(trace,"lampOn"),lamp?1:0);
                GLES30.glUniform1f(loc(trace,"dayScale"),dayScale());
                    GLES30.glUniform1i(loc(trace,"lowPrecision"),precision);
                    GLES30.glUniform1f(loc(trace,"yaw"),yaw);GLES30.glUniform1f(loc(trace,"pitch"),pitch);
                    int rows=Math.max(1,Math.min(height,(projectMode?((index<2?49152:98304)/batch):mode==2?320000:160000)/Math.max(1,width)));
                    int count=Math.min(rows,height-tileY);
                    GLES30.glEnable(GLES30.GL_SCISSOR_TEST);
                    GLES30.glScissor(0,tileY,width,count);
                    photoTraceTimer.begin();
                    try{GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);}finally{photoTraceTimer.end();}
                    GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
                    tileY+=count;
                    if(tileY>=height){
                        current=next;index+=batch;tileY=0;
                        if(adapt&&index>=(projectMode?24:64)&&(index%(projectMode?16:32))<batch&&index<limit)probeConvergence();
                    }
                }
                boolean fsrDrawn=false;
                if(index==0||(mode==0&&index<Math.min(8,limit)&&!paused)){
                    drawPreview();
                    if(projectMode)report("Первый проход · "+Math.min(100,tileY*100/height)+"% · "+width+"×"+height);
                }else{
                updatePhotoMeter(earlyDone||index>=limit||paused);
                fsrDrawn=(earlyDone||index>=limit||paused)&&drawFsr();
                if(!fsrDrawn){
                boolean recon=reconstruct&&denoiseMode>=2&&(earlyDone||index>=limit||paused)&&buildGuide();
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
                GLES30.glViewport(0,0,screenW,screenH);
                if(recon){
                    GLES30.glUseProgram(upscaleProgram);bind(upscaleProgram,"image",textures[current]);
                    GLES30.glUniform2f(loc(upscaleProgram,"size"),screenW,screenH);
                    bindUnit(upscaleProgram,"guideDepth",fullGuide[0],1);
                    bindUnit(upscaleProgram,"guideNormal",fullGuide[1],2);
                    bindUnit(upscaleProgram,"guideAlbedo",fullGuide[3],3);
                    bindUnit(upscaleProgram,"lowDepth",cacheTextures[0],4);
                    bindUnit(upscaleProgram,"lowNormal",cacheTextures[1],5);
                    bindUnit(upscaleProgram,"lowAlbedo",cacheTextures[3],6);
                    GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                }else{
                GLES30.glUseProgram(display);bind(display,"image",textures[current]);photoToneUniforms();
                GLES30.glUniform2f(loc(display,"size"),screenW,screenH);
                GLES30.glUniform1i(loc(display,"lowPrecision"),precision);
                GLES30.glUniform1i(loc(display,"denoise"),DenoisePolicy.filter(denoiseMode,index,earlyDone||index>=limit||paused));
                GLES30.glUniform1i(loc(display,"samples"),index);
                boolean guided=fastCache&&cacheReady&&!cacheUnavailable&&precision==0;
                GLES30.glUniform1i(loc(display,"guided"),guided?1:0);
                bindUnit(display,"guideDepth",guided?cacheTextures[0]:textures[current],3);
                bindUnit(display,"guideNormal",guided?cacheTextures[1]:textures[current],4);
                bindUnit(display,"guideAlbedo",guided?cacheTextures[3]:textures[current],5);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                }
                }
                }
                int error=GLES30.glGetError();if(error!=GLES30.GL_NO_ERROR)throw new IllegalStateException("GL 0x"+Integer.toHexString(error));
                if(tileY==0&&(earlyDone||index<=4||index%16==0||index>=limit||paused)){
                    if(!projectMode)GLES30.glFinish();
                    double seconds=(System.nanoTime()-start)/1e9;
                    if((earlyDone||index>=limit)&&completedSeconds==0){completedSeconds=seconds;if(projectMode)runOnUiThread(()->{if(projectUiMode==2&&photoStarted&&projectChrome!=null)projectChrome.photoReady(true);});}
                    if(completedSeconds>0)seconds=completedSeconds;
                    report(String.format(java.util.Locale.US,"%s · %dx%d · %s · %d/%d spp · %.1f s · %.1f spp/s · %s%s%s%s",gpu,width,height,precision==0?"FP16":"RGBA8",index,limit,seconds,index/Math.max(.001,seconds),(useHd()?preview.hdTriangles+" tri HD":meshMode?triangleCount+" tri":"BOX"),cached?(hybridReady?" · HYBRID P77 EDGE AA":" · CACHE"):" · EXACT",adapt?" · ADAPT":" · FIXED",(earlyDone?" · готово":(paused?" · пауза":""))+(denoiseMode==3&&index>=4&&!earlyDone&&index<limit&&!paused&&(mode!=0||index>=8)?" · DN LIVE":"")+(referenceFurniture?" · REF RT ONLY":"")+(new String[]{" · PHOTO A"," · PHOTO P55"," · PHOTO P56"," · PHOTO P57"}[photoMaterialMode])+(fsrDrawn?" · FSR ACTIVE":(!fsr?" · FSR OFF":(fsrEasu==0||fsrRcas==0?" · FSR FALLBACK":(width>=screenW||height>=screenH?" · FSR NATIVE":(earlyDone||index>=limit||paused?" · FSR FALLBACK":" · FSR WAIT"))))))+(projectMode?(photoMeterSample>=0?" · PORTAL MIS · AUTO EV":" · PORTAL MIS"):"")+" · RT tile"+photoTraceTimer.label());
                }
                if(!earlyDone&&(!paused||!projectMode&&index==0)&&index<limit)surface.requestRender();
            }catch(Exception e){fail(e);}
        }
        void exportProjectPhoto(){
            if(!projectMode||projectView!=2||mode!=2||index<1||(!earlyDone&&index<(precision==0?requestedSamples:Math.min(requestedSamples,48)))){
                runOnUiThread(()->android.widget.Toast.makeText(MainActivity.this,"Сначала завершите фоторендер",android.widget.Toast.LENGTH_SHORT).show());return;
            }
            int[] target=null;
            try{
                // Export the actual accumulated resolution and tone-mapped image,
                // not a screen capture, with no UI overlays or composition grid.
                target=colorTarget(width,height,false);
                if(target==null)throw new IllegalStateException("Нет памяти для сохранения");
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,target[1]);
                GLES30.glViewport(0,0,width,height);GLES30.glDisable(GLES30.GL_DEPTH_TEST);GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
                GLES30.glUseProgram(display);bind(display,"image",textures[current]);photoToneUniforms();
                GLES30.glUniform2f(loc(display,"size"),width,height);
                GLES30.glUniform1i(loc(display,"lowPrecision"),precision);
                GLES30.glUniform1i(loc(display,"denoise"),DenoisePolicy.filter(denoiseMode,index,true));
                GLES30.glUniform1i(loc(display,"samples"),index);
                boolean guided=fastCache&&cacheReady&&!cacheUnavailable&&precision==0;
                GLES30.glUniform1i(loc(display,"guided"),guided?1:0);
                bindUnit(display,"guideDepth",guided?cacheTextures[0]:textures[current],3);
                bindUnit(display,"guideNormal",guided?cacheTextures[1]:textures[current],4);
                bindUnit(display,"guideAlbedo",guided?cacheTextures[3]:textures[current],5);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                int w=width,h=height;
                ByteBuffer rgba=ByteBuffer.allocateDirect(w*h*4);
                GLES30.glReadPixels(0,0,w,h,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE,rgba);
                if(GLES30.glGetError()!=0)throw new IllegalStateException("Не удалось прочитать кадр");
                rgba.rewind();
                new Thread(()->{
                    android.graphics.Bitmap bitmap=null;
                    android.net.Uri uri=null;
                    try{
                        int[] pixels=new int[w*h];
                        for(int y=h-1;y>=0;y--)for(int x=0;x<w;x++){
                            int r=rgba.get()&255,g=rgba.get()&255,b=rgba.get()&255;rgba.get();
                            pixels[y*w+x]=0xff000000|(r<<16)|(g<<8)|b;
                        }
                        bitmap=android.graphics.Bitmap.createBitmap(pixels,w,h,android.graphics.Bitmap.Config.ARGB_8888);
                        String name="Zamer_"+System.currentTimeMillis()+".png";
                        if(android.os.Build.VERSION.SDK_INT>=29){
                            android.content.ContentValues values=new android.content.ContentValues();
                            values.put(android.provider.MediaStore.Images.Media.DISPLAY_NAME,name);
                            values.put(android.provider.MediaStore.Images.Media.MIME_TYPE,"image/png");
                            values.put(android.provider.MediaStore.Images.Media.RELATIVE_PATH,"Pictures/Zamer");
                            values.put(android.provider.MediaStore.Images.Media.IS_PENDING,1);
                            uri=getContentResolver().insert(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values);
                            if(uri==null)throw new java.io.IOException("MediaStore");
                            try(java.io.OutputStream out=getContentResolver().openOutputStream(uri)){
                                if(out==null||!bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out))throw new java.io.IOException("PNG");
                            }
                            values.clear();values.put(android.provider.MediaStore.Images.Media.IS_PENDING,0);getContentResolver().update(uri,values,null,null);
                        }else{
                            java.io.File dir=getExternalFilesDir(android.os.Environment.DIRECTORY_PICTURES);
                            if(dir==null)throw new java.io.IOException("Pictures");
                            try(java.io.FileOutputStream out=new java.io.FileOutputStream(new java.io.File(dir,name))){
                                if(!bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out))throw new java.io.IOException("PNG");
                            }
                        }
                        runOnUiThread(()->android.widget.Toast.makeText(MainActivity.this,"Фото сохранено · "+w+"×"+h,android.widget.Toast.LENGTH_LONG).show());
                    }catch(Exception e){
                        if(uri!=null)getContentResolver().delete(uri,null,null);
                        runOnUiThread(()->android.widget.Toast.makeText(MainActivity.this,"Ошибка сохранения фото",android.widget.Toast.LENGTH_LONG).show());
                    }finally{if(bitmap!=null)bitmap.recycle();}
                },"Zamer-photo-export").start();
            }catch(Exception e){runOnUiThread(()->android.widget.Toast.makeText(MainActivity.this,"Ошибка экспорта: "+e.getMessage(),android.widget.Toast.LENGTH_LONG).show());}
            finally{GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);if(target!=null){GLES30.glDeleteTextures(1,new int[]{target[0]},0);GLES30.glDeleteFramebuffers(1,new int[]{target[1]},0);}surface.requestRender();}
        }
        int loc(int program,String name){return GLES30.glGetUniformLocation(program,name);}
        void bind(int program,String name,int tex){
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,tex);
            GLES30.glUniform1i(loc(program,name),0);
        }
        int shader(int type,String code){
            int id=GLES30.glCreateShader(type);GLES30.glShaderSource(id,code);GLES30.glCompileShader(id);
            int[] ok=new int[1];GLES30.glGetShaderiv(id,GLES30.GL_COMPILE_STATUS,ok,0);
            if(ok[0]==0){String log=GLES30.glGetShaderInfoLog(id);GLES30.glDeleteShader(id);throw new IllegalStateException(log);}
            return id;
        }
        int program(String v,String f){
            int vs=shader(GLES30.GL_VERTEX_SHADER,v),fs=shader(GLES30.GL_FRAGMENT_SHADER,f);
            int p=GLES30.glCreateProgram();GLES30.glAttachShader(p,vs);GLES30.glAttachShader(p,fs);GLES30.glLinkProgram(p);
            GLES30.glDeleteShader(vs);GLES30.glDeleteShader(fs);
            int[] ok=new int[1];GLES30.glGetProgramiv(p,GLES30.GL_LINK_STATUS,ok,0);
            if(ok[0]==0)throw new IllegalStateException(GLES30.glGetProgramInfoLog(p));
            return p;
        }
    }
}
