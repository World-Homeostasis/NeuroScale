import org.neuroscale.neuroscale.Vault;
import java.nio.file.*;
import java.util.Arrays;
import javax.crypto.AEADBadTagException;
public class VaultCheck {
 public static void main(String[] args)throws Exception{
  Path dir=Path.of(args[0]);
  byte[] data=Files.readAllBytes(dir.resolve("snapshot.json"));
  char[] pass="Demo-Test-Only-030".toCharArray();
  byte[] blob=Vault.convert(true,pass,data);
  Files.write(dir.resolve("test.nsb"),blob);
  byte[] restored=Vault.convert(false,pass,Files.readAllBytes(dir.resolve("test.nsb")));
  if(!Arrays.equals(data,restored))throw new AssertionError();
  Files.write(dir.resolve("restored.json"),restored);
  try {Vault.convert(false,"wrong-password".toCharArray(),blob);throw new AssertionError();}
  catch(AEADBadTagException expected){}
  blob[blob.length-1]^=1;
  try{Vault.convert(false,pass,blob);throw new AssertionError();}
  catch(AEADBadTagException expected){}
  System.out.println("Vault round trip OK. Wrong password and modified file rejected.");
 }
}
