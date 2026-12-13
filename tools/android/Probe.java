import java.lang.reflect.*;
import java.nio.ByteBuffer;

public class Probe {
  static Object nw(String c, Class<?>[] t, Object... a) throws Exception {
    Constructor<?> k = Class.forName(c).getConstructor(t); return k.newInstance(a);
  }
  static Object call(Object o, String m, Class<?>[] t, Object... a) throws Exception {
    return o.getClass().getMethod(m, t).invoke(o, a);
  }
  static Object stat(String c, String m, Class<?>[] t, Object... a) throws Exception {
    return Class.forName(c).getMethod(m, t).invoke(null, a);
  }
  public static void main(String[] a) throws Exception {
    String path = a[0], name = a.length > 1 ? a[1] : null;
    Object ex = nw("android.media.MediaExtractor", new Class<?>[]{});
    call(ex, "setDataSource", new Class<?>[]{String.class}, path);
    call(ex, "selectTrack", new Class<?>[]{int.class}, 0);
    Object fmt = call(ex, "getTrackFormat", new Class<?>[]{int.class}, 0);
    String mime = (String) call(fmt, "getString", new Class<?>[]{String.class}, "mime");
    int w = (Integer) call(fmt, "getInteger", new Class<?>[]{String.class}, "width");
    int h = (Integer) call(fmt, "getInteger", new Class<?>[]{String.class}, "height");
    Object ir = stat("android.media.ImageReader", "newInstance",
        new Class<?>[]{int.class, int.class, int.class, int.class}, w, h, 34, 4);
    Object surf = call(ir, "getSurface", new Class<?>[]{});
    Object c = name == null
        ? stat("android.media.MediaCodec", "createDecoderByType", new Class<?>[]{String.class}, mime)
        : stat("android.media.MediaCodec", "createCodecByName", new Class<?>[]{String.class}, name);
    String cname = (String) call(c, "getName", new Class<?>[]{});
    System.out.println("mime=" + mime + " size=" + w + "x" + h + " decoder=" + cname);
    call(c, "configure", new Class<?>[]{Class.forName("android.media.MediaFormat"),
        Class.forName("android.view.Surface"), Class.forName("android.media.MediaCrypto"),
        int.class}, fmt, surf, null, 0);
    call(c, "start", new Class<?>[]{});
    Object bi = nw("android.media.MediaCodec$BufferInfo", new Class<?>[]{});
    int sent = 0, frames = 0; boolean eos = false;
    for (int i = 0; i < 4000; i++) {
      int ix = eos ? -1 : (Integer) call(c, "dequeueInputBuffer",
          new Class<?>[]{long.class}, 5000L);
      if (ix >= 0) {
        ByteBuffer buf = (ByteBuffer) call(c, "getInputBuffer", new Class<?>[]{int.class}, ix);
        int n = (Integer) call(ex, "readSampleData",
            new Class<?>[]{ByteBuffer.class, int.class}, buf, 0);
        eos = n < 0;
        long pts = eos ? 0 : (Long) call(ex, "getSampleTime", new Class<?>[]{});
        call(c, "queueInputBuffer", new Class<?>[]{int.class, int.class, int.class, long.class, int.class},
            ix, 0, eos ? 0 : n, pts, eos ? 4 : 0);
        if (!eos) { sent++; call(ex, "advance", new Class<?>[]{}); }
      }
      int o = (Integer) call(c, "dequeueOutputBuffer", new Class<?>[]{bi.getClass(), long.class}, bi, 5000L);
      if (o >= 0) {
        Field f = bi.getClass().getField("flags"); int flags = f.getInt(bi);
        Field sz = bi.getClass().getField("size"); int size = sz.getInt(bi);
        if (size > 0 && (flags & 2) == 0) frames++;
        call(c, "releaseOutputBuffer", new Class<?>[]{int.class, boolean.class}, o, false);
        if ((flags & 4) != 0) {
          System.out.println("sent=" + sent + " frames=" + frames + " EOS");
          call(c, "stop", new Class<?>[]{});
          System.exit(sent == frames && frames > 0 ? 0 : 2);
        }
      }
    }
    System.out.println("timeout sent=" + sent + " frames=" + frames);
    System.exit(3);
  }
}
