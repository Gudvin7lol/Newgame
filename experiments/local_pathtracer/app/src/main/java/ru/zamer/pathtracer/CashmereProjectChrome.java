package ru.zamer.pathtracer;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.*;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Native counterpart of the Cashmere design tokens. Only presentation lives here;
 * the existing P91 renderer owns the camera, modes and GPU settings. */
final class CashmereProjectChrome {
    static final int BACKGROUND=0xff181512,SURFACE=0xff28231f,HIGH=0xff362f29,
        OUTLINE=0xff403932,ACCENT=0xffe3c5a2,INK=0xff201c14,TEXT=0xfffcf6ed,MUTED=0xffc4b9ac;
    interface Actions {
        void back();void quality();void center();void pause();void select(int mode);
        void walkFromPlan();void movement();void roof();void photo();void fullscreen();void save();void walls();void freeWalk();void lights();void nextSwitch();void top();void daylight(int choice);void tune(int power,int kelvin,boolean strip);
    }
    private final Context context;
    private final Actions actions;
    private final TextView[] tabs=new TextView[3];
    private TextView pause;
    private final TextView quality,title;
    private final LinearLayout tools,header,footer;
    private final TextView roof,fullscreen,photoButton,center,photoSecondary,walls,freeWalk,lights,top;
    private final LinearLayout photoActions;
    private String photoQuality="960 px · 32 spp";
    private int currentDay;
    private int power=100,kelvin=3200;
    private boolean strip;
    void stripState(boolean value){strip=value;}
    void lighting(){
        final android.app.Dialog dialog=new android.app.Dialog(context);
        dialog.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        LinearLayout sheet=new LinearLayout(context);
        sheet.setOrientation(LinearLayout.VERTICAL);
        sheet.setPadding(dp(22),dp(22),dp(22),dp(18));
        sheet.setBackground(shape(BACKGROUND,OUTLINE,24));
        sheet.addView(label("Освещение",21,TEXT,true));
        TextView hint=label("Включённые светильники и кухонная лента",13,MUTED,false);
        hint.setPadding(0,dp(6),0,dp(12));sheet.addView(hint);
        for(int i=0;i<2;i++){
            boolean warm=i==1;
            TextView value=label("",15,TEXT,true);sheet.addView(value);
            android.widget.SeekBar bar=new android.widget.SeekBar(context);
            bar.setMax(warm?43:39);
            bar.setProgress(warm?(kelvin-2200)/100:power/5-1);
            bar.setThumbTintList(ColorStateList.valueOf(ACCENT));
            bar.setProgressTintList(ColorStateList.valueOf(ACCENT));
            Runnable display=()->value.setText(warm?"Температура   "+kelvin+" К":"Яркость   "+power+" %");
            display.run();
            bar.setOnSeekBarChangeListener(new android.widget.SeekBar.OnSeekBarChangeListener(){
                public void onProgressChanged(android.widget.SeekBar b,int v,boolean user){
                    if(!user)return;
                    if(warm)kelvin=2200+v*100;else power=(v+1)*5;
                    display.run();actions.tune(power,kelvin,strip);
                }
                public void onStartTrackingTouch(android.widget.SeekBar b){}
                public void onStopTrackingTouch(android.widget.SeekBar b){}
            });
            sheet.addView(bar,new LinearLayout.LayoutParams(-1,dp(52)));
        }
        android.widget.Switch toggle=new android.widget.Switch(context);
        toggle.setText("Лента под шкафами");toggle.setTextColor(TEXT);toggle.setChecked(strip);
        toggle.setOnCheckedChangeListener((v,on)->{strip=on;actions.tune(power,kelvin,on);});
        sheet.addView(toggle,new LinearLayout.LayoutParams(-1,dp(48)));
        TextView ok=label("Готово",15,INK,true);ok.setGravity(Gravity.CENTER);
        ok.setBackground(ripple(ACCENT,ACCENT,14,false));
        ok.setOnClickListener(v->dialog.dismiss());sheet.addView(ok,new LinearLayout.LayoutParams(-1,dp(46)));
        dialog.setContentView(sheet);
        android.view.Window w=dialog.getWindow();
        w.setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(Color.TRANSPARENT));
        w.setGravity(Gravity.BOTTOM);w.setDimAmount(.08f);
        dialog.show();w.setLayout(-1,-2);
    }
    private void dayPicker(){
        showQualitySheet("Свет за окном","Светильники переключаются отдельно",
            new String[]{"День","Закат","Сумерки","Ночь"},
            new String[]{"Нейтральное небо","Тёплый боковой свет","Приглушённый свет с улицы","Лунный свет и окна города"},
            currentDay,i->{currentDay=i;actions.daylight(i);});
    }
    private boolean photoComplete=false,roofVisible=false;
    private final View grid,line;
    private boolean expanded=false,rendering=false;
    private int currentMode;
    private final TextView viewChip;
    private final FrameLayout modeDock;
    private final View indicator;
    private boolean elevation=false;
    void ready(){
        if(elevation)return;
        for(View entry:new View[]{tools,viewChip,footer}){
            entry.setTranslationY(dp(8));
            entry.animate().alpha(1).translationY(0).setDuration(320).setInterpolator(new android.view.animation.DecelerateInterpolator()).start();
        }
    }
    private void selectTab(int index,boolean animate){
        final TextView tab=tabs[index];
        if(tab.getWidth()==0)return;
        FrameLayout.LayoutParams lp=(FrameLayout.LayoutParams)indicator.getLayoutParams();
        if(lp.width!=tab.getWidth()){lp.width=tab.getWidth();indicator.setLayoutParams(lp);}
        indicator.animate().cancel();
        if(animate)indicator.animate().translationX(tab.getLeft()).setDuration(250)
            .setInterpolator(new android.view.animation.AccelerateDecelerateInterpolator()).start();
        else indicator.setTranslationX(tab.getLeft());
    }
    private void cameraSheet(){
        if(currentMode==0){
            String[] labels={topActive?"Вернуть объёмный вид":"Вид сверху",
                walls.isSelected()?"Вернуть стены":"Скрыть стены",
                topActive?"Вписать квартиру":roofVisible?"Открыть потолок":"Показать потолок",topActive?"Полный экран":"Вписать квартиру","Старт прогулки"};
            showQualitySheet("Вид и слои","Меняется только отображение проекта",labels,
                new String[]{"Камера","Стены и проёмы",topActive?"Сброс камеры":"Обзор помещений",topActive?"Скрыть панели":"Сброс камеры","Потяни от точки старта в сторону взгляда"},-1,
                i->{if(i==4)actions.walkFromPlan();else if(i==0)actions.top();else if(i==1)actions.walls();else if(i==2){if(topActive)actions.center();else actions.roof();}else if(topActive)actions.fullscreen();else actions.center();});
        }else if(currentMode==1){
            showQualitySheet("Прогулка","Камера и освещение",
              new String[]{freeWalk.isSelected()?"Включить столкновения":"Проходить сквозь объекты",
                lights.isSelected()?"Выключить весь свет":"Включить весь свет","Время суток","К выключателю","Настроить свет","Вернуться к старту","Управление"},
              new String[]{"Перемещение","Светильники квартиры","День, закат, сумерки или ночь","По очереди · нажми на клавишу","Яркость, температура, лента","Исходная точка","Скорость шага и чувствительность"},-1,
              i->{if(i==0)actions.freeWalk();else if(i==1)actions.lights();else if(i==2)dayPicker();else if(i==3)actions.nextSwitch();else if(i==4)lighting();else if(i==6)actions.movement();else actions.center();});
        }else if(rendering)actions.quality();
        else showQualitySheet("Настройки кадра","Фоторендер",
            new String[]{"Качество фото","Время суток","Настроить свет"},
            new String[]{photoQuality,"День, закат, сумерки или ночь","Яркость, температура, лента"},-1,
            i->{if(i==0)actions.quality();else if(i==1)dayPicker();else lighting();});
    }
    CashmereProjectChrome(Context c,LinearLayout root,FrameLayout viewport,TextView status,Actions a){
        context=c;actions=a;
        root.setBackgroundColor(BACKGROUND);
        header=new LinearLayout(c);
        header.setGravity(Gravity.CENTER_VERTICAL);header.setPadding(dp(12),dp(8),dp(12),dp(8));
        header.setBackgroundColor(BACKGROUND);
        TextView back=iconButton("Назад",Glyph.BACK,a::back);
        header.addView(back,new LinearLayout.LayoutParams(dp(44),dp(44)));
        LinearLayout headings=new LinearLayout(c);headings.setOrientation(LinearLayout.VERTICAL);
        headings.setPadding(dp(12),0,dp(8),0);
        title=label("3D-проект",19,TEXT,true);
        status.setSingleLine(true);status.setEllipsize(android.text.TextUtils.TruncateAt.END);
        title.setSingleLine(true);title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        headings.addView(title,new LinearLayout.LayoutParams(-1,-2));
        if(status.getParent() instanceof LinearLayout)((LinearLayout)status.getParent()).removeView(status);
        status.setTextSize(11);status.setTextColor(MUTED);status.setPadding(0,dp(3),0,0);
        status.setMinHeight(dp(22));status.setGravity(Gravity.CENTER_VERTICAL);
        status.setContentDescription("Диагностика движка P91, нажмите для подробностей");
        headings.addView(status,new LinearLayout.LayoutParams(-1,-2));
        header.addView(headings,new LinearLayout.LayoutParams(0,-2,1));
        quality=iconButton("Настройки качества",Glyph.SETTINGS,a::quality);
        header.addView(quality,new LinearLayout.LayoutParams(dp(44),dp(44)));
        root.addView(header,0,new LinearLayout.LayoutParams(-1,-2));
        line=new View(c);line.setBackgroundColor(OUTLINE);
        root.addView(line,1,new LinearLayout.LayoutParams(-1,dp(1)));

        viewChip=label("Вид и слои  ⌄",13,ACCENT,true);
        viewChip.setGravity(Gravity.CENTER);viewChip.setPadding(dp(13),0,dp(13),0);
        viewChip.setBackground(ripple(0xf02a2521,0x80695442,20,false));
        viewChip.setOnClickListener(v->cameraSheet());
        FrameLayout.LayoutParams chip=new FrameLayout.LayoutParams(-2,dp(42),Gravity.TOP|Gravity.LEFT);
        chip.setMargins(dp(12),dp(14),0,0);viewport.addView(viewChip,chip);
        // Controls are placed above the SurfaceView, never on a second viewport.
        tools=new LinearLayout(c);tools.setOrientation(LinearLayout.VERTICAL);
        tools.setBackground(shape(0xe623201d,0x80695442,24));
        tools.setPadding(dp(4),dp(4),dp(4),dp(4));
        tools.setElevation(dp(6));
        center=iconButton("Вернуть камеру в исходное положение",Glyph.CENTER,a::center);
        center.setBackground(ripple(Color.TRANSPARENT,Color.TRANSPARENT,20,false));
        tools.addView(center,new LinearLayout.LayoutParams(dp(48),dp(48)));
        pause=iconButton("Приостановить фоторендер",Glyph.PAUSE,a::pause);
        pause.setBackground(ripple(Color.TRANSPARENT,Color.TRANSPARENT,20,false));
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(dp(48),dp(48));p.topMargin=dp(3);
        tools.addView(pause,p);pause.setVisibility(View.GONE);
        FrameLayout.LayoutParams dock=new FrameLayout.LayoutParams(-2,-2,Gravity.TOP|Gravity.RIGHT);
        dock.setMargins(dp(10),dp(14),dp(12),0);viewport.addView(tools,dock);

        roof=iconButton("Показать или скрыть потолок",Glyph.CUBE,a::roof);
        roof.setBackground(ripple(Color.TRANSPARENT,Color.TRANSPARENT,20,false));
        LinearLayout.LayoutParams rp=new LinearLayout.LayoutParams(dp(48),dp(48));rp.topMargin=dp(3);tools.addView(roof,rp);
        fullscreen=iconButton("Полноэкранный вид",Glyph.EXPAND,a::fullscreen);
        fullscreen.setBackground(ripple(Color.TRANSPARENT,Color.TRANSPARENT,20,false));
        LinearLayout.LayoutParams fp=new LinearLayout.LayoutParams(dp(48),dp(48));fp.topMargin=dp(3);tools.addView(fullscreen,fp);
        top=iconButton("Вид сверху",Glyph.TOP,a::top);
        walls=iconButton("Скрыть стены",Glyph.WALL,a::walls);
        freeWalk=iconButton("Проходить сквозь объекты",Glyph.GHOST,a::freeWalk);
        lights=iconButton("Включить светильники",Glyph.LIGHT,a::lights);
        for(TextView control:new TextView[]{top,walls,freeWalk,lights}){LinearLayout.LayoutParams cp=new LinearLayout.LayoutParams(dp(48),dp(48));cp.topMargin=dp(3);tools.addView(control,cp);}
        grid=new View(c){final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);@Override protected void onDraw(Canvas canvas){p.setColor(0x66ffffff);p.setStrokeWidth(dp(1));for(int i=1;i<=2;i++){float x=getWidth()*i/3f,y=getHeight()*i/3f;canvas.drawLine(x,0,x,getHeight(),p);canvas.drawLine(0,y,getWidth(),y,p);}}};
        viewport.addView(grid,0,new FrameLayout.LayoutParams(-1,-1));
        // SurfaceView is below the window layer; keep the noninteractive grid above it.
        grid.bringToFront();tools.bringToFront();grid.setClickable(false);grid.setVisibility(View.GONE);
        footer=new LinearLayout(c);footer.setOrientation(LinearLayout.VERTICAL);
        footer.setPadding(dp(12),dp(10),dp(12),dp(12));footer.setBackgroundColor(BACKGROUND);
        LinearLayout group=new LinearLayout(c);group.setGravity(Gravity.CENTER_VERTICAL);
        modeDock=new FrameLayout(c);modeDock.setBackground(shape(SURFACE,0xff55483b,26));
        modeDock.setElevation(dp(5));
        indicator=new View(c);indicator.setBackground(shape(ACCENT,0xfff0d7b8,21));
        FrameLayout.LayoutParams highlight=new FrameLayout.LayoutParams(dp(1),dp(54));
        highlight.topMargin=dp(5);modeDock.addView(indicator,highlight);
        group.setPadding(dp(5),dp(5),dp(5),dp(5));
        modeDock.addView(group,new FrameLayout.LayoutParams(-1,dp(64)));
        group.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->{if(r-l!=or-ol)selectTab(currentMode,false);});
        String[] names={"3D-план","Прогулка","Фоторендер"};int[] glyphs={Glyph.CUBE,Glyph.WALK,Glyph.CAMERA};
        for(int i=0;i<3;i++){
            final int mode=i;TextView v=label(names[i],12,MUTED,true);
            v.setGravity(Gravity.CENTER);v.setSingleLine(true);v.setClickable(true);v.setFocusable(true);
            v.setContentDescription(names[i]);v.setOnClickListener(x->actions.select(mode));
            tabs[i]=v;
            LinearLayout.LayoutParams item=new LinearLayout.LayoutParams(0,dp(54),1);
            if(i>0)item.leftMargin=dp(3);group.addView(v,item);
            setIcon(v,glyphs[i],MUTED,true);
        }
        // Fixed-height composition actions; no empty export row and no resize
        // when an accumulated photo becomes ready.
        photoActions=new LinearLayout(c);photoActions.setGravity(Gravity.CENTER_VERTICAL);
        photoSecondary=label(photoQuality,12,TEXT,true);photoSecondary.setGravity(Gravity.CENTER);
        photoSecondary.setSingleLine(true);photoSecondary.setBackground(ripple(SURFACE,OUTLINE,14,false));
        photoSecondary.setOnClickListener(v->{if(rendering)a.photo();else a.quality();});
        photoActions.addView(photoSecondary,new LinearLayout.LayoutParams(0,dp(48),1));
        photoButton=label("Рендер",15,INK,true);photoButton.setGravity(Gravity.CENTER);
        photoButton.setBackground(ripple(ACCENT,Color.TRANSPARENT,14,true));
        photoButton.setOnClickListener(v->{if(rendering&&photoComplete)a.save();else if(!rendering)a.photo();else a.pause();});
        LinearLayout.LayoutParams primary=new LinearLayout.LayoutParams(0,dp(48),1.2f);primary.leftMargin=dp(8);
        photoActions.addView(photoButton,primary);
        LinearLayout.LayoutParams renderParams=new LinearLayout.LayoutParams(-1,dp(48));renderParams.bottomMargin=dp(10);footer.addView(photoActions,renderParams);
        footer.addView(modeDock,new LinearLayout.LayoutParams(-1,dp(64)));root.addView(footer,new LinearLayout.LayoutParams(-1,-2));
        tools.setAlpha(0f);viewChip.setAlpha(0f);footer.setAlpha(0f);
        update(0,false);roofState(false);wallState(true);walkState(false);lightState(true);topState(false);
    }
    void elevationOnly(){elevation=true;tools.setAlpha(1);viewChip.setVisibility(View.GONE);title.setText("Развёртка · 3D");footer.setVisibility(View.GONE);quality.setVisibility(View.GONE);for(TextView v:new TextView[]{roof,fullscreen,top,walls,freeWalk,lights,pause})v.setVisibility(View.GONE);}
    boolean isExpanded(){return expanded;}
    void toggleFullscreen(){
        expanded=!expanded;
        viewChip.setVisibility(expanded?View.GONE:View.VISIBLE);
        if(!expanded)modeDock.post(()->selectTab(currentMode,false));
        header.setVisibility(expanded?View.GONE:View.VISIBLE);footer.setVisibility(expanded?View.GONE:View.VISIBLE);line.setVisibility(expanded?View.GONE:View.VISIBLE);
        setIcon(fullscreen,expanded?Glyph.COLLAPSE:Glyph.EXPAND,ACCENT,false);
        fullscreen.setContentDescription(expanded?"Выйти из полноэкранного вида":"Полноэкранный вид");
    }
    void roofState(boolean visible){
        roofVisible=visible;
        roof.setSelected(visible);
        roof.setContentDescription(visible?"Скрыть потолок":"Показать потолок");
        roof.setBackground(ripple(visible?ACCENT:Color.TRANSPARENT,Color.TRANSPARENT,20,visible));
        setIcon(roof,Glyph.ROOF,visible?INK:ACCENT,false);
    }
    private void toolState(TextView button,int glyph,boolean active,String description){button.setSelected(active);button.setContentDescription(description);button.setBackground(ripple(active?ACCENT:Color.TRANSPARENT,Color.TRANSPARENT,20,active));setIcon(button,glyph,active?INK:ACCENT,false);}
    private boolean topActive=false;
    void topState(boolean active){topActive=active;toolState(top,Glyph.TOP,active,active?"Объёмный вид":"Вид сверху");roof.setVisibility(currentMode==0&&!active?View.VISIBLE:View.GONE);if(active)roofState(false);}
    void wallState(boolean show){toolState(walls,Glyph.WALL,!show,show?"Скрыть стены":"Показать стены");}
    void walkState(boolean free){toolState(freeWalk,Glyph.GHOST,free,free?"Включить столкновения":"Проходить сквозь объекты");}
    void lightState(boolean on){toolState(lights,Glyph.LIGHT,on,on?"Выключить светильники":"Включить светильники");}
    void setPhotoQuality(int choice){
        photoQuality=new String[]{"720 px · 12 spp","960 px · 32 spp","1280 px · 64 spp","1920 px · 96 spp"}[choice];
        if(!rendering)photoSecondary.setText(photoQuality);
    }
    void photoReady(boolean ready){
        photoComplete=ready;
        if(rendering&&ready){photoButton.setText("Сохранить PNG");pause.setVisibility(View.GONE);}
    }
    void photoState(boolean active){
        rendering=active;lights.setVisibility(currentMode!=0&&!(currentMode==2&&active)?View.VISIBLE:View.GONE);photoComplete=false;photoSecondary.setText(active?"К кадру":photoQuality);
        photoButton.setText(active?"Пауза":"Рендер");
        grid.setVisibility(currentMode==2&&!active?View.VISIBLE:View.GONE);
        pause.setVisibility(View.GONE);center.setVisibility(currentMode==2&&active?View.GONE:View.VISIBLE);
    }
    void update(int mode,boolean paused){
        selectTab(mode,currentMode!=mode);
        if(!elevation){
            viewChip.setText(mode==0?"Вид и слои  ⌄":mode==1?"Движение и свет  ⌄":"Настройки кадра  ⌄");
            title.setText(mode==0?"3D-проект":mode==1?"Прогулка":"Фоторендер");
        }
        if(currentMode!=mode){
            title.animate().cancel();title.setTranslationX(dp(mode>currentMode?15:-15));title.setAlpha(.4f);
            title.animate().translationX(0).alpha(1).setDuration(220).start();
            tools.animate().cancel();tools.setTranslationX(dp(10));tools.setAlpha(.55f);
            tools.animate().translationX(0).alpha(1).setDuration(240).start();
        }
        currentMode=mode;
        if(mode==2&&expanded)toggleFullscreen();
        roof.setVisibility(mode==0&&!topActive?View.VISIBLE:View.GONE);
        top.setVisibility(mode==0?View.VISIBLE:View.GONE);
        walls.setVisibility(mode==0?View.VISIBLE:View.GONE);
        freeWalk.setVisibility(mode==1?View.VISIBLE:View.GONE);
        lights.setVisibility(mode!=0&&!(mode==2&&rendering)?View.VISIBLE:View.GONE);
        fullscreen.setVisibility(mode!=2?View.VISIBLE:View.GONE);
        center.setVisibility(mode==2&&rendering?View.GONE:View.VISIBLE);
        photoActions.setVisibility(mode==2?View.VISIBLE:View.GONE);
        grid.setVisibility(mode==2&&!rendering?View.VISIBLE:View.GONE);
        int[] icons={Glyph.CUBE,Glyph.WALK,Glyph.CAMERA};
        for(int i=0;i<tabs.length;i++){
            boolean active=mode==i;TextView v=tabs[i];
            if(active&&!v.isSelected()){v.setAlpha(.5f);v.animate().alpha(1f).setDuration(220).start();}
            v.setSelected(active);v.setTextColor(active?INK:MUTED);
            setIcon(v,icons[i],active?INK:MUTED,true);
            v.setBackground(ripple(Color.TRANSPARENT,Color.TRANSPARENT,19,active));
        }
        pause.setVisibility(View.GONE);
        if(mode==2&&rendering&&!photoComplete)photoButton.setText(paused?"Продолжить":"Пауза");
        setIcon(pause,paused?Glyph.PLAY:Glyph.PAUSE,ACCENT,false);
        pause.setContentDescription(paused?"Продолжить фоторендер":"Приостановить фоторендер");
        quality.setContentDescription(mode==2?"Качество фоторендера":"Качество 3D");
    }
    void showQualitySheet(String title,String subtitle,String[] names,String[] details,int selected,java.util.function.IntConsumer onSelect){
        final android.app.Dialog dialog=new android.app.Dialog(context);
        dialog.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        LinearLayout sheet=new LinearLayout(context);sheet.setOrientation(LinearLayout.VERTICAL);
        sheet.setPadding(dp(18),dp(10),dp(18),dp(18));sheet.setBackground(shape(BACKGROUND,OUTLINE,24));
        View handle=new View(context);handle.setBackground(shape(0xff77695b,Color.TRANSPARENT,3));
        LinearLayout.LayoutParams grip=new LinearLayout.LayoutParams(dp(36),dp(4));grip.gravity=Gravity.CENTER_HORIZONTAL;grip.bottomMargin=dp(16);sheet.addView(handle,grip);
        TextView heading=label(title,20,TEXT,true);sheet.addView(heading,new LinearLayout.LayoutParams(-1,-2));
        TextView hint=label(subtitle,12,MUTED,false);hint.setPadding(0,dp(6),0,dp(16));sheet.addView(hint,new LinearLayout.LayoutParams(-1,-2));
        for(int i=0;i<names.length;i++){
            final int choice=i;boolean active=i==selected;
            LinearLayout row=new LinearLayout(context);row.setGravity(Gravity.CENTER_VERTICAL);row.setPadding(dp(14),dp(12),dp(14),dp(12));
            row.setBackground(ripple(active?HIGH:SURFACE,active?ACCENT:OUTLINE,14,false));row.setClickable(true);row.setFocusable(true);row.setSelected(active);
            LinearLayout labels=new LinearLayout(context);labels.setOrientation(LinearLayout.VERTICAL);
            labels.addView(label(names[i],15,TEXT,true));TextView sub=label(details[i],12,MUTED,false);sub.setPadding(0,dp(5),0,0);labels.addView(sub);
            row.addView(labels,new LinearLayout.LayoutParams(0,-2,1));
            TextView mark=label(active?"✓":"○",20,active?ACCENT:MUTED,true);mark.setGravity(Gravity.CENTER);row.addView(mark,new LinearLayout.LayoutParams(dp(28),dp(36)));
            row.setContentDescription(names[i]+", "+details[i]+(active?", выбрано":""));
            row.setOnClickListener(v->{dialog.dismiss();onSelect.accept(choice);});
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.bottomMargin=dp(8);sheet.addView(row,lp);
        }
        TextView cancel=label("Закрыть",14,ACCENT,true);cancel.setGravity(Gravity.CENTER);cancel.setBackground(ripple(SURFACE,OUTLINE,12,false));cancel.setOnClickListener(v->dialog.dismiss());sheet.addView(cancel,new LinearLayout.LayoutParams(-1,dp(44)));
        android.widget.ScrollView scroll=new android.widget.ScrollView(context);
        scroll.addView(sheet);dialog.setContentView(scroll);dialog.setCanceledOnTouchOutside(true);dialog.show();
        android.view.Window window=dialog.getWindow();if(window!=null){window.setBackgroundDrawableResource(android.R.color.transparent);window.setLayout(-1,-2);window.setGravity(Gravity.BOTTOM);window.addFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);window.setDimAmount(.58f);window.setNavigationBarColor(BACKGROUND);}
    }
    private int dp(float x){return Math.round(x*context.getResources().getDisplayMetrics().density);}
    private TextView label(String text,int sp,int color,boolean bold){
        TextView v=new TextView(context);
        android.animation.StateListAnimator states=new android.animation.StateListAnimator();
        for(boolean pressed:new boolean[]{true,false}){
            float scale=pressed?.91f:1f;
            android.animation.ObjectAnimator animation=android.animation.ObjectAnimator.ofPropertyValuesHolder(v,
                android.animation.PropertyValuesHolder.ofFloat("scaleX",scale),
                android.animation.PropertyValuesHolder.ofFloat("scaleY",scale));
            animation.setDuration(pressed?85:160);
            states.addState(pressed?new int[]{android.R.attr.state_pressed}:new int[]{},animation);
        }
        v.setStateListAnimator(states);
        v.setText(text);v.setTextSize(sp);v.setTextColor(color);
        v.setTypeface(Typeface.create("sans-serif",bold?Typeface.BOLD:Typeface.NORMAL));v.setIncludeFontPadding(false);
        return v;
    }
    private TextView iconButton(String description,int glyph,Runnable callback){
        TextView v=label("",14,ACCENT,false);v.setGravity(Gravity.CENTER);
        v.setClickable(true);v.setFocusable(true);v.setContentDescription(description);
        v.setBackground(ripple(SURFACE,OUTLINE,12,false));v.setOnClickListener(x->callback.run());
        // A single centered icon using a top compound drawable and no text.
        setIcon(v,glyph,ACCENT,false);
        v.setPadding(0,dp(11),0,0);
        if(android.os.Build.VERSION.SDK_INT>=26)v.setTooltipText(description);
        return v;
    }
    private void setIcon(TextView v,int kind,int tint,boolean withText){
        Glyph icon=new Glyph(kind,tint,dp(withText?21:24));
        if(withText)v.setPadding(0,dp(7),0,0);
        v.setCompoundDrawablePadding(withText?dp(3):0);
        v.setCompoundDrawablesWithIntrinsicBounds(null,icon,null,null);
    }
    private GradientDrawable shape(int color,int border,int radius){
        GradientDrawable d=new GradientDrawable();d.setColor(color);d.setCornerRadius(dp(radius));
        if(border!=Color.TRANSPARENT)d.setStroke(dp(1),border);return d;
    }
    private Drawable ripple(int color,int border,int radius,boolean light){
        return new RippleDrawable(ColorStateList.valueOf(light?0x28201c14:0x30e3c5a2),
            shape(color,border,radius),shape(Color.WHITE,Color.TRANSPARENT,radius));
    }
    /** Small resolution-independent line icons matching the Flutter icon weights. */
    private static final class Glyph extends Drawable{
        static final int BACK=0,SETTINGS=1,CENTER=2,CUBE=3,WALK=4,CAMERA=5,PAUSE=6,PLAY=7,EXPAND=8,ROOF=9,COLLAPSE=10,WALL=11,GHOST=12,LIGHT=13,TOP=14;
        final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);final int type,size;
        Glyph(int type,int color,int size){this.type=type;this.size=size;p.setColor(color);
            p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.7f);p.setStrokeCap(Paint.Cap.ROUND);p.setStrokeJoin(Paint.Join.ROUND);}
        @Override public int getIntrinsicWidth(){return size;}
        @Override public int getIntrinsicHeight(){return size;}
        private void line(Canvas c,float a,float b,float d,float e){c.drawLine(a,b,d,e,p);}
        private void path(Canvas c,float... xy){Path q=new Path();q.moveTo(xy[0],xy[1]);for(int i=2;i<xy.length;i+=2)q.lineTo(xy[i],xy[i+1]);c.drawPath(q,p);}
        @Override public void draw(Canvas c){
            Rect b=getBounds();c.save();c.translate(b.left,b.top);c.scale(b.width()/24f,b.height()/24f);
            switch(type){
                case BACK:path(c,14,5,7,12,14,19);line(c,7,12,20,12);break;
                case SETTINGS:{
                    Path gear=new Path();
                    for(int i=0;i<32;i++){double a=i*Math.PI/16.;float r=i%4==0||i%4==3?8f:10f;float x=12+r*(float)Math.cos(a),y=12+r*(float)Math.sin(a);if(i==0)gear.moveTo(x,y);else gear.lineTo(x,y);}
                    gear.close();c.drawPath(gear,p);c.drawCircle(12,12,3.2f,p);break;}
                case ROOF:path(c,3,10,12,4,21,10,12,16,3,10);path(c,3,14,3,17,12,22,21,17,21,14);break;
                case TOP:path(c,4,4,20,4,20,20,4,20,4,4);line(c,12,4,12,20);line(c,12,12,20,12);break;
                case WALL:path(c,3,5,21,5,21,19,3,19,3,5);line(c,3,12,21,12);line(c,12,5,12,12);line(c,8,12,8,19);line(c,17,12,17,19);break;
                case GHOST:path(c,5,20,5,10,7,5,12,3,17,5,19,10,19,20,15,17,12,20,9,17,5,20);c.drawCircle(9,10,1,p);c.drawCircle(15,10,1,p);break;
                case LIGHT:c.drawCircle(12,9,6,p);path(c,9,14,9,18,15,18,15,14);line(c,10,21,14,21);break;
                case COLLAPSE:path(c,3,9,9,9,9,3);path(c,21,9,15,9,15,3);path(c,15,21,15,15,21,15);path(c,9,21,9,15,3,15);break;
                case CENTER:
                    c.drawCircle(12,12,6,p);c.drawCircle(12,12,1.3f,p);
                    line(c,12,2,12,6);line(c,12,18,12,22);line(c,2,12,6,12);line(c,18,12,22,12);break;
                case CUBE:
                    path(c,12,2.5f,21,7.5f,21,16.5f,12,21.5f,3,16.5f,3,7.5f,12,2.5f);
                    path(c,3,7.5f,12,12.5f,21,7.5f);line(c,12,12.5f,12,21.5f);break;
                case WALK:
                    c.drawCircle(13,4,2,p);path(c,9,21,12,15,12,9,8,12,5,12);
                    path(c,12,9,16,12,19,12);path(c,12,15,17,21);break;
                case CAMERA:
                    path(c,3,7,7,7,9,4.5f,15,4.5f,17,7,21,7,21,19,3,19,3,7);
                    c.drawCircle(12,13,3.8f,p);break;
                case PAUSE:line(c,9,6,9,18);line(c,15,6,15,18);break;
                case PLAY:path(c,8,5,19,12,8,19,8,5);break;
                case EXPAND:path(c,3,9,3,3,9,3);path(c,15,3,21,3,21,9);path(c,21,15,21,21,15,21);path(c,9,21,3,21,3,15);break;
            }c.restore();
        }
        @Override public void setAlpha(int a){p.setAlpha(a);invalidateSelf();}
        @Override public void setColorFilter(ColorFilter f){p.setColorFilter(f);invalidateSelf();}
        @Override public int getOpacity(){return PixelFormat.TRANSLUCENT;}
    }
}
