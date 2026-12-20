package ru.zamer.engineering.lab;
import android.app.Activity;
import android.os.Bundle;
import android.webkit.*;
import android.view.*;
public class Main extends Activity {
 WebView w;
 public void onCreate(Bundle b){
  super.onCreate(b);
  w=new WebView(this);
  w.setBackgroundColor(0xff191613);
  setContentView(w);
  w.setOnApplyWindowInsetsListener((v,i)->{
   v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());
   return i;
  });
  w.requestApplyInsets();
  WebSettings s=w.getSettings();
  s.setDomStorageEnabled(true);
  s.setJavaScriptEnabled(true);
  s.setAllowContentAccess(false);
  s.setAllowFileAccess(false);
  w.setWebViewClient(new WebViewClient(){
    public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){return true;}
  });
  w.loadUrl("file:///android_asset/index.html");
 }
 public void onBackPressed(){w.evaluateJavascript("window.backAction && backAction()",v->{if(!"true".equals(v))finish();});}
}
