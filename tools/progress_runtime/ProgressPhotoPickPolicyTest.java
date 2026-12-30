package com.example.noura.testing;

import com.example.noura.ProgressPhotoPickPolicy;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.Arrays;
import java.util.Base64;
import java.util.zip.CRC32;

public final class ProgressPhotoPickPolicyTest {
    private static int checks = 0;
    private static void need(boolean value) {if (!value) throw new AssertionError("SYNTHETIC_NATIVE_POLICY_FAILURE");checks++;}
    private interface Work {void run() throws Exception;}
    private static void denied(Work work) throws Exception {
        try {work.run();throw new AssertionError("EXPECTED_DENIAL");}
        catch (IOException error) {need(error.getMessage().equals("PRIVATE_PHOTO_UNAVAILABLE"));}
    }
    private static byte[] png() {return Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==");}
    private static void word(byte[] b,int at,int value) {b[at]=(byte)(value>>>24);b[at+1]=(byte)(value>>>16);b[at+2]=(byte)(value>>>8);b[at+3]=(byte)value;}
    private static byte[] pngSize(int w,int h) {byte[] b=png();word(b,16,w);word(b,20,h);CRC32 c=new CRC32();c.update(b,12,17);word(b,29,(int)c.getValue());return b;}
    private static byte[] jpeg(int w,int h) {return new byte[]{(byte)255,(byte)216,(byte)255,(byte)192,0,17,8,(byte)(h>>>8),(byte)h,(byte)(w>>>8),(byte)w,3,1,17,0,2,17,0,3,17,0,(byte)255,(byte)217};}
    public static void main(String[] args) throws Exception {
        ProgressPhotoPickPolicy.validate(png());checks++;
        ProgressPhotoPickPolicy.validate(jpeg(2048,2048));checks++;
        ProgressPhotoPickPolicy.validate(pngSize(5000,4000));checks++;
        denied(()->ProgressPhotoPickPolicy.validate(pngSize(5001,4000)));
        denied(()->ProgressPhotoPickPolicy.validate(pngSize(0,1)));
        denied(()->ProgressPhotoPickPolicy.validate(pngSize(Integer.MAX_VALUE,Integer.MAX_VALUE)));
        denied(()->ProgressPhotoPickPolicy.validate(jpeg(65535,65535)));
        denied(()->ProgressPhotoPickPolicy.validate(jpeg(0,1)));
        denied(()->ProgressPhotoPickPolicy.validate(new byte[]{1,2,3,4}));
        denied(()->ProgressPhotoPickPolicy.validate(new byte[0]));
        denied(()->ProgressPhotoPickPolicy.validate("GIF89a".getBytes()));
        byte[] bad=png();bad[29]^=1;denied(()->ProgressPhotoPickPolicy.validate(bad));
        denied(()->ProgressPhotoPickPolicy.validate(new byte[ProgressPhotoPickPolicy.MAX_BYTES+1]));
        byte[] exact=new byte[ProgressPhotoPickPolicy.MAX_BYTES];System.arraycopy(png(),0,exact,0,png().length);
        byte[] result=ProgressPhotoPickPolicy.readBounded(new ByteArrayInputStream(exact),()->false);need(result.length==exact.length);Arrays.fill(result,(byte)0);
        byte[] tooBig=Arrays.copyOf(exact,exact.length+1);
        denied(()->ProgressPhotoPickPolicy.readBounded(new ByteArrayInputStream(tooBig),()->false));
        final byte[][] seen={null};InputStream tiny=new ByteArrayInputStream(png()) {
            @Override public synchronized int read(byte[] b,int at,int n) {seen[0]=b;return super.read(b,at,Math.min(n,3));}
        };
        byte[] value=ProgressPhotoPickPolicy.readBounded(tiny,()->false);need(Arrays.equals(value,png()));
        boolean cleared=true;for(byte b:seen[0])cleared&=b==0;need(cleared);
        denied(()->ProgressPhotoPickPolicy.readBounded(new InputStream(){@Override public int read(){throw new AssertionError("MUST_NOT_READ");}},()->true));
        denied(()->ProgressPhotoPickPolicy.readBounded(new InputStream(){@Override public int read()throws IOException{throw new IOException("SYNTHETIC_PRIVATE_URI");}},()->false));
        denied(()->ProgressPhotoPickPolicy.readBounded(new InputStream(){@Override public int read(){return 0;}@Override public int read(byte[] b,int o,int n){return 0;}},()->false));
        final int[] polls={0};denied(()->ProgressPhotoPickPolicy.readBounded(new ByteArrayInputStream(png()),()->++polls[0]>2));
        System.out.println("{\"status\":\"PASS\",\"checks\":"+checks+",\"Android_device_run\":false}");
    }
}
