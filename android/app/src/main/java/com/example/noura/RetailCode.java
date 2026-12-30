package com.example.noura;

/** EAN-8, EAN-13 and UPC-A. Only luminance is examined, never retained. */
final class RetailCode {
    private static final String[] PARITY = {
        "LLLLLL","LLGLGG","LLGGLG","LLGGGL","LGLLGG",
        "LGGLLG","LGGGLL","LGLGLG","LGLGGL","LGGLGL"
    };
    // Widths of successive stripes. G is the reverse of L. R inverts color.
    private static final int[] WIDTHS = {3211,2221,2122,1411,1132,1231,1114,1312,1213,3112};

    static String read(byte[] y, int w, int h) {
        if (w < 16 || h < 16 || Math.max(w, h) < 140 ||
                y == null || y.length / w < h) return null;
        int[] runs = new int[Math.max(w,h)];
        for (int i = -4; i <= 4; i++) {
            int row = (h/2 + i*h/24)*w;
            int col = w/2 + i*w/24;
            for (int direction = 1; direction >= -1; direction -= 2) {
                String code = line(y,row+(direction<0?w-1:0),direction,w,runs);
                if (code != null) return code;
                if (h >= 140) {
                    code = line(y,col+(direction<0?(h-1)*w:0),direction*w,h,runs);
                    if (code != null) return code;
                }
            }
        }
        // Short bars tilted in the preview can miss every axis-aligned
        // scan line. Try two shallow slopes through the aiming area without
        // rotating or retaining a camera frame, using the same strict decoder.
        byte[] strip = new byte[runs.length];
        for (int slope = -1; slope <= 1; slope += 2) {
            String code = tilted(y, w, h, 1, w, slope, strip, runs);
            if (code == null) code = tilted(y, h, w, w, 1, slope, strip, runs);
            if (code != null) return code;
        }
        return null;
    }

    private static String tilted(byte[] y, int length, int breadth, int stride,
                                 int crossStride, int slope, byte[] strip, int[] runs) {
        if (length < 140) return null;
        int n = 0;
        for (int i = 0; i < length; i++) {
            int cross = breadth / 2 + slope * ((i - length / 2) / 5);
            if (cross >= 0 && cross < breadth) {
                strip[n++] = y[i * stride + cross * crossStride];
            }
        }
        if (n < 140) return null;
        String code = line(strip, 0, 1, n, runs);
        return code == null ? line(strip, n - 1, -1, n, runs) : code;
    }

    private static String line(byte[] y, int start, int step, int len, int[] runs) {
        int min=255, max=0;
        for (int i=0; i<len; i++) {
            int v=y[start+i*step]&255;
            min=Math.min(min,v);
            max=Math.max(max,v);
        }
        if (max-min<45) return null;
        int n=0, from=0;
        boolean black=false;
        for (int i=0; i<len; i++) {
            int v=y[start+i*step]&255;
            if (black != (v < (min+max)/2)) {
                runs[n++]=i-from;
                from=i;
                black=!black;
            }
        }
        if (n==len) return null;
        runs[n++]=len-from;
        for (int i=1; i+43<n; i+=2) {
            int unit=runs[i]+runs[i+1]+runs[i+2];
            if (unit<5 || runs[i-1]*3<unit*4) continue;
            for (int half=6; half>=4; half-=2) {
                int end=i+11+8*half;
                if (end>=n || runs[end]*3<unit*4) continue;
                String code=decode(runs,i,half,unit/3.0);
                if (code!=null) return code;
            }
        }
        return null;
    }

    private static String decode(int[] r,int start,int half,double unit) {
        int middle=start+3+4*half, last=middle+5+4*half;
        for(int i=0;i<5;i++) {
            if (Math.abs(r[middle+i]-unit)>unit*0.65) return null;
            if (i<3 && (Math.abs(r[start+i]-unit)>unit*0.65 ||
                        Math.abs(r[last+i]-unit)>unit*0.65)) return null;
        }
        StringBuilder digits=new StringBuilder(), parity=new StringBuilder();
        for(int j=0;j<half*2;j++) {
            int a=start+3+4*j+(j>=half?5:0);
            double scale=(r[a]+r[a+1]+r[a+2]+r[a+3])/7.0;
            if (Math.abs(scale-unit)>unit*0.4) return null;
            int normal=0, reverse=0, factor=1;
            for(int k=0;k<4;k++) {
                int width=(int)Math.round(r[a+k]/scale);
                if (width<1 || width>4) return null;
                normal=normal*10+width;
                reverse+=factor*width;
                factor*=10;
            }
            int digit=-1;
            for(int k=0;k<10;k++) {
                if (normal==WIDTHS[k]) { digit=k; parity.append('L'); break; }
                if (half==6 && j<half && reverse==WIDTHS[k]) { digit=k; parity.append('G'); break; }
            }
            if (digit<0) return null;
            digits.append(digit);
        }
        if (half==6) {
            int first=java.util.Arrays.asList(PARITY).indexOf(parity.substring(0,6));
            if (first<0) return null;
            digits.insert(0,first);
        }
        int sum=0;
        for(int i=digits.length()-1, m=1;i>=0;i--,m=4-m) sum+=(digits.charAt(i)-'0')*m;
        return sum>0 && sum%10==0 ? digits.toString() : null;
    }
}
