// 可移植 NSB 备份使用独立口令。设备密钥与开屏认证不随备份迁移。
package org.neuroscale.neuroscale;
import java.security.SecureRandom;
import java.util.Arrays;
import javax.crypto.*;
import javax.crypto.spec.*;

public final class Vault {
  private Vault() {}
  public static byte[] convert(boolean seal, char[] password, byte[] input) throws Exception {
    if (input.length > 33554432 || (seal && input.length > 33554384)) throw new IllegalArgumentException();
    byte[] header = new byte[32];
    if (seal) {
      new SecureRandom().nextBytes(header);
      header[0]='N'; header[1]='S'; header[2]='B'; header[3]=1;
    } else {
      if (input.length<48 || input[0]!='N'||input[1]!='S'||input[2]!='B'||input[3]!=1) throw new IllegalArgumentException();
      System.arraycopy(input,0,header,0,32);
    }
    PBEKeySpec spec=new PBEKeySpec(password,Arrays.copyOfRange(header,4,20),600000,256);
    byte[] key=SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();
    spec.clearPassword();
    try {
      Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
      cipher.init(seal?Cipher.ENCRYPT_MODE:Cipher.DECRYPT_MODE,new SecretKeySpec(key,"AES"),new GCMParameterSpec(128,header,20,12));
      // 头部也参与认证，读写时必须保持相同布局。
      cipher.updateAAD(header);
      if (!seal) return cipher.doFinal(input,32,input.length-32);
      byte[] result=Arrays.copyOf(header,48+input.length);
      cipher.doFinal(input,0,input.length,result,32);
      return result;
    } finally { Arrays.fill(key,(byte)0); }
  }
}
