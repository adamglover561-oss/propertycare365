package uk.co.propertycare360.journeyqa;
import android.app.Activity;
import android.os.Bundle;
import android.webkit.*;
import android.util.Log;
public class Probe extends Activity {
 WebView w; String[] pages={"domestic","cornwall","software"};int page=0,tries;
 public void onCreate(Bundle b){super.onCreate(b);w=new WebView(this);setContentView(w);
 w.getSettings().setAllowFileAccess(true);w.getSettings().setJavaScriptEnabled(true);
 w.getSettings().setDomStorageEnabled(true);w.getSettings().setUseWideViewPort(true);
 Log.i("ProbeQA",w.getSettings().getUserAgentString());next();}
 void next(){if(page==3){Log.i("ProbeQA","DONE");return;}tries=0;
 w.loadUrl("file:///android_asset/"+pages[page]+".html");poll();}
 void poll(){w.postDelayed(()->w.evaluateJavascript("window.testResult || ''",s->{
 if(s!=null && s.contains("PASS "+pages[page]+" ")||s!=null&&s.contains("FAIL")||++tries>=18){
 Log.i("ProbeQA",pages[page]+" "+s);page++;next();}else poll();
 }),1000);}
}
