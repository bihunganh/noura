package com.example.noura;

import java.util.Arrays;

public class RetailCodeTest {
    private static final String[] L={"0001101","0011001","0010011","0111101","0100011",
        "0110001","0101111","0111011","0110111","0001011"};
    private static String invert(String bits) {
        return bits.replace('0','x').replace('1','0').replace('x','1');
    }
    private static String pattern(String payload,String parity) {
        StringBuilder s=new StringBuilder("00000000000101");
        for(int i=0;i<payload.length();i++) {
            String v=L[payload.charAt(i)-48];
            if(i==parity.length()) s.append("01010");
            if(i>=parity.length()) v=invert(v);
            else if(parity.charAt(i)=='G') v=new StringBuilder(invert(v)).reverse().toString();
            s.append(v);
        }
        return s+"10100000000000";
    }
    public static void main(String[] args) {
        int cases=0;
        for(String[] spec:new String[][]{
            {"006381333931","LGLLGG","4006381333931"},
            {"036000291452","LLLLLL","0036000291452"},
            {"96385074","LLLL","96385074"},
            {"96385075","LLLL",null},
            {"00000000","LLLL",null},
            {"006381333931","GGGGGG",null}
        }) {
            String bits=pattern(spec[0],spec[1]);
            for(int scale=2;scale<=6;scale++) for(int turn=0;turn<4;turn++) {
                int width=bits.length()*scale;
                byte[] y=new byte[width*width];
                Arrays.fill(y,(byte)210);
                for(int x=0;x<width;x++) for(int k=width/3;k<width*2/3;k++) {
                    int j=turn<2?x:width-x-1;
                    int value=bits.charAt(x/scale)=='1'?28:210;
                    y[turn%2==0?k*width+j:j*width+k]=(byte)(value+(x+k)%15);
                }
                String code=RetailCode.read(y,width,width);
                if(!java.util.Objects.equals(spec[2],code)) throw new AssertionError(spec[0]+" "+turn+" "+code);
                cases++;
            }
        }
        if(RetailCode.read(new byte[256*256],256,256)!=null) throw new AssertionError();
        System.out.println("PASS "+cases+" synthetic rotations/scale/checksum/parity + blank");
    }
}
