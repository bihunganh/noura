package com.example.noura;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ImageDecoder;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.Map;
import java.util.HashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.atomic.AtomicBoolean;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** RAM-only Android28+ encoder. No provider secret/network/file/URI access. */
public final class ProgressPhotoJpegEncoder implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final ScheduledExecutorService timer = Executors.newSingleThreadScheduledExecutor();
    private MethodChannel channel;
    private Job active;
    private boolean detached;
    // Independent native gate; no MethodChannel input can activate it.
    private boolean gateOpen() {
        return (BuildConfig.DEBUG || (BuildConfig.M6_PROFILE_DEV
            && BuildConfig.BUILD_TYPE.equals("profile")
            && BuildConfig.APPLICATION_ID.equals("com.example.noura.assistantm6dev"))) && ((BuildConfig.PROGRESS_PHOTO_NATIVE_ENABLED
            && BuildConfig.APPLICATION_ID.equals("com.example.noura.progressm3candidate"))
            || (BuildConfig.M6_PRIVATE_PHOTOS && BuildConfig.M5_RECORDS_DEV
            && BuildConfig.ASSISTANT_DEV && BuildConfig.APPLICATION_ID.equals("com.example.noura.assistantm6dev")));
    }
    private static final class Job {
        final String id; final AtomicBoolean cancelled = new AtomicBoolean();
        MethodChannel.Result result;
        ScheduledFuture<?> timeout;
        Job(String id, MethodChannel.Result result) { this.id=id;this.result=result; }
    }
    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        channel=new MethodChannel(binding.getBinaryMessenger(),"noura.progress.photo.jpeg");
        channel.setMethodCallHandler(this);
    }
    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        if (!(call.arguments instanceof Map)) { deny(result);return; }
        Map<?,?> args=(Map<?,?>)call.arguments;Object value=args.get("request_id");
        if (!(value instanceof String) || !((String)value).matches("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$")) { deny(result);return; }
        String id=(String)value;
        if (call.method.equals("cancel") && args.size()==1) {
            if(active!=null && active.id.equals(id))cancel(active);result.success(null);return;
        }
        if (!call.method.equals("normalize") || args.size()!=2 || !(args.get("bytes") instanceof byte[])
            || !gateOpen() || detached || active!=null || Build.VERSION.SDK_INT<28) { deny(result);return; }
        byte[] supplied=(byte[])args.get("bytes");
        if(supplied.length<4 || supplied.length>10485760) { deny(result);return; }
        byte[] input=Arrays.copyOf(supplied,supplied.length);Job job=new Job(id,result);active=job;
        job.timeout=timer.schedule(()->main.post(()->cancel(job)),15,TimeUnit.SECONDS);
        worker.execute(()->{
            byte[] output=null;
            try { output=encode(input,job.cancelled); } catch(Exception|OutOfMemoryError ignored) { /* generic only */ }
            finally { Arrays.fill(input,(byte)0); }
            final byte[] jpeg=output;
            main.post(()->{
                try {
                    if(job.result!=null) {
                        if(!detached && !job.cancelled.get() && jpeg!=null) {
                            Map<String,Object> reply=new HashMap<>();reply.put("request_id",job.id);reply.put("bytes",jpeg);job.result.success(reply);
                        } else deny(job.result);
                        job.result=null;
                    }
                } finally { if(job.timeout!=null)job.timeout.cancel(false);if(jpeg!=null)Arrays.fill(jpeg,(byte)0);if(active==job)active=null; }
            });
        });
    }
    private void cancel(Job job) {
        if(job.timeout!=null)job.timeout.cancel(false);
        job.cancelled.set(true);if(job.result!=null){deny(job.result);job.result=null;}
        // Decoder cancellation is cooperative. Keep ONE occupied worker until
        // it settles; never grow threads or treat timeout as completed output.
    }
    private static void deny(MethodChannel.Result result) { result.error("PHOTO_JPEG_UNAVAILABLE","Private photo unavailable",null); }
    private static byte[] encode(byte[] input,AtomicBoolean cancelled) throws Exception {
        boolean jpeg=input[0]==(byte)255 && input[1]==(byte)216;
        boolean png=input.length>=8 && Arrays.equals(Arrays.copyOf(input,8),new byte[]{(byte)137,80,78,71,13,10,26,10});
        if(!jpeg && !png)throw new IllegalArgumentException();
        if(png) {
            int at=8;
            while(at+12<=input.length) {
                long length=((input[at]&255L)<<24)|((input[at+1]&255L)<<16)|((input[at+2]&255L)<<8)|(input[at+3]&255L);
                if(length>input.length-at-12)throw new IllegalArgumentException();
                if(input[at+4]=='a'&&input[at+5]=='c'&&input[at+6]=='T'&&input[at+7]=='L')throw new IllegalArgumentException();
                at+=(int)length+12;
            }
        }
        if(cancelled.get())throw new IllegalStateException();
        Bitmap decoded=null,clean=null;
        CappedOutput out=new CappedOutput();
        try {
            decoded=ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(input)),(decoder,info,source)->{
                int w=info.getSize().getWidth(),h=info.getSize().getHeight();
                if(w<1 || h<1 || (long)w*h>20000000L)throw new IllegalArgumentException();
                decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
                decoder.setOnPartialImageListener(error->false);
                double scale=Math.min(1.0,2048.0/Math.max(w,h));
                decoder.setTargetSize(Math.max(1,(int)Math.round(w*scale)),Math.max(1,(int)Math.round(h*scale)));
            });
            if(cancelled.get())throw new IllegalStateException();
            // ImageDecoder applies encoded orientation. Repaint only pixels on
            // white, then JPEG85: no original EXIF/GPS/XMP/ICC/comment transfer.
            clean=Bitmap.createBitmap(decoded.getWidth(),decoded.getHeight(),Bitmap.Config.ARGB_8888);
            Canvas canvas=new Canvas(clean);canvas.drawColor(Color.WHITE);canvas.drawBitmap(decoded,0,0,null);
            if(!clean.compress(Bitmap.CompressFormat.JPEG,85,out)||cancelled.get())throw new IllegalStateException();
            return out.toByteArray();
        } finally { if(decoded!=null)decoded.recycle();if(clean!=null)clean.recycle();out.wipe(); }
    }
    private static final class CappedOutput extends ByteArrayOutputStream {
        @Override public synchronized void write(byte[] b,int off,int len) { if(len>5242880-count)throw new IllegalStateException();super.write(b,off,len); }
        @Override public synchronized void write(int b) { if(count>=5242880)throw new IllegalStateException();super.write(b); }
        synchronized void wipe(){Arrays.fill(buf,(byte)0);reset();}
    }
    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        detached=true;if(active!=null)cancel(active);if(channel!=null)channel.setMethodCallHandler(null);worker.shutdownNow();timer.shutdownNow();
    }
}
