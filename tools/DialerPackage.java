import java.lang.reflect.Method;
import java.security.MessageDigest;

public final class DialerPackage {
    private static final String PACKAGE = "com.google.android.dialer";
    // SHA-256 of Google's google_dialer signing certificate.
    private static final String GOOGLE_CERTIFICATE =
            "e2d049f3a01192f620b1240615fa8c13badc553c22bc6fddfca45c84d8fc545d";

    public static void main(String[] args) throws Exception {
        Class<?> serviceManager = Class.forName("android.os.ServiceManager");
        Object binder = serviceManager.getMethod("getService", String.class)
                .invoke(null, "package");
        Class<?> stub = Class.forName("android.content.pm.IPackageManager$Stub");
        Object manager = stub.getMethod("asInterface", Class.forName("android.os.IBinder"))
                .invoke(null, binder);

        Class<?> packageManager = Class.forName("android.content.pm.PackageManager");
        int flags = packageManager.getField("GET_SIGNATURES").getInt(null)
                | packageManager.getField("GET_PERMISSIONS").getInt(null);
        Class<?> api = Class.forName("android.content.pm.IPackageManager");
        Object info;
        Method getPackageInfo;
        try {
            getPackageInfo = api.getMethod("getPackageInfo", String.class, long.class, int.class);
        } catch (NoSuchMethodException legacyAndroid) {
            getPackageInfo = api.getMethod("getPackageInfo", String.class, int.class, int.class);
        }
        // Reflection unboxes and widens int flags when the interface takes long.
        info = getPackageInfo.invoke(manager, PACKAGE, flags, 0);
        if (info == null) {
            throw new IllegalStateException("Google Phone package is missing.");
        }

        Class<?> packageInfo = info.getClass();
        Object[] signatures = (Object[]) packageInfo.getField("signatures").get(info);
        if (signatures == null || signatures.length != 1) {
            throw new SecurityException("Unexpected Google Phone signing certificate count.");
        }
        Object signature = signatures[0];
        byte[] certificate = (byte[]) signature.getClass().getMethod("toByteArray").invoke(signature);
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(certificate);
        StringBuilder fingerprint = new StringBuilder();
        for (byte value : digest) {
            fingerprint.append(String.format("%02x", value & 0xff));
        }
        if (!GOOGLE_CERTIFICATE.contentEquals(fingerprint)) {
            throw new SecurityException("Unrecognized Google Phone signing certificate.");
        }

        Object app = packageInfo.getField("applicationInfo").get(info);
        Class<?> appInfo = app.getClass();
        System.out.println("package:" + appInfo.getField("sourceDir").get(app));
        String[] splits = (String[]) appInfo.getField("splitSourceDirs").get(app);
        if (splits != null) {
            for (String split : splits) {
                System.out.println("package:" + split);
            }
        }
        String[] permissions = (String[]) packageInfo.getField("requestedPermissions").get(info);
        if (permissions != null) {
            for (String permission : permissions) {
                System.out.println("permission:" + permission);
            }
        }
    }
}
