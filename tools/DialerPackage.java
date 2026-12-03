import java.lang.reflect.Method;

public final class DialerPackage {
    private static final String PACKAGE = "com.google.android.dialer";
    private static final String GOOGLE_CERTIFICATE =
            "e2d049f3a01192f620b1240615fa8c13badc553c22bc6fddfca45c84d8fc545d";
    private static final int USER = 0;

    private final Class<?> packageApi = Class.forName("android.content.pm.IPackageManager");
    private final Object packageManager = connect(packageApi, "package");
    private final Class<?> permissionInfo = Class.forName("android.content.pm.PermissionInfo");
    private final int privilegedFlag = permissionInfo.getField("PROTECTION_FLAG_PRIVILEGED").getInt(null);
    private final Method permissionInfoMethod;
    private final Object permissionManager;

    private DialerPackage() throws Exception {
        Class<?> permissionApi;
        Object service;
        try {
            permissionApi = Class.forName("android.permission.IPermissionManager");
            service = connect(permissionApi, "permissionmgr");
        } catch (ClassNotFoundException legacyAndroid) {
            permissionApi = packageApi; // Android 9 and 10
            service = packageManager;
        }
        permissionManager = service;
        permissionInfoMethod = permissionApi.getMethod(
                "getPermissionInfo", String.class, String.class, int.class);
    }

    private static Object connect(Class<?> api, String name) throws Exception {
        Class<?> serviceManager = Class.forName("android.os.ServiceManager");
        Object binder = serviceManager.getMethod("getService", String.class).invoke(null, name);
        if (binder == null) {
            throw new IllegalStateException("Android service is unavailable: " + name);
        }
        Class<?> stub = Class.forName(api.getName() + "$Stub");
        return stub.getMethod("asInterface", Class.forName("android.os.IBinder")).invoke(null, binder);
    }

    private Object packageInfo(String name) throws Exception {
        int flags = Class.forName("android.content.pm.PackageManager").getField("GET_PERMISSIONS").getInt(null);
        Method getPackageInfo;
        try {
            getPackageInfo = packageApi.getMethod("getPackageInfo", String.class, long.class, int.class);
        } catch (NoSuchMethodException legacyAndroid) {
            getPackageInfo = packageApi.getMethod("getPackageInfo", String.class, int.class, int.class);
        }
        return getPackageInfo.invoke(packageManager, name, flags, USER);
    }

    private boolean hasGoogleCertificate() throws Exception {
        byte[] digest = new byte[GOOGLE_CERTIFICATE.length() / 2];
        for (int i = 0; i < digest.length; i++) {
            digest[i] = (byte) Integer.parseInt(GOOGLE_CERTIFICATE.substring(i * 2, i * 2 + 2), 16);
        }
        int sha256 = Class.forName("android.content.pm.PackageManager").getField("CERT_INPUT_SHA256").getInt(null);
        return (boolean) packageApi.getMethod("hasSigningCertificate", String.class, byte[].class, int.class)
                .invoke(packageManager, PACKAGE, digest, sha256);
    }

    private Object permissionInfo(String name) throws Exception {
        return permissionInfoMethod.invoke(permissionManager, name, "android", 0);
    }

    private boolean isPrivilegedPermission(Object info) throws Exception {
        return info != null && (permissionInfo.getField("protectionLevel").getInt(info) & privilegedFlag) != 0;
    }

    private static boolean dialerPermission(String name) {
        switch (name) {
            case "android.permission.CONTROL_INCALL_EXPERIENCE":
            case "android.permission.MODIFY_PHONE_STATE":
            case "android.permission.READ_PRIVILEGED_PHONE_STATE":
                return true;
            default:
                return false;
        }
    }

    private static Object printApp(Object info) throws Exception {
        Object app = info.getClass().getField("applicationInfo").get(info);
        Class<?> appApi = Class.forName("android.content.pm.ApplicationInfo");
        int flags = appApi.getField("flags").getInt(app);
        int systemFlags = appApi.getField("FLAG_SYSTEM").getInt(null)
                | appApi.getField("FLAG_UPDATED_SYSTEM_APP").getInt(null);
        System.out.println("system=" + ((flags & systemFlags) != 0));
        System.out.println("privileged=" + appApi.getMethod("isPrivilegedApp").invoke(app));
        return app;
    }

    private void inspect(boolean install, String carService) throws Exception {
        Object info = packageInfo(PACKAGE);
        System.out.println("installed=" + (info != null));
        if (info == null) {
            return;
        }

        boolean trusted = hasGoogleCertificate();
        System.out.println("trusted=" + trusted);
        if (install && !trusted) {
            throw new SecurityException("Unrecognized Google Phone signing certificate.");
        }
        Object app = printApp(info);
        Class<?> appInfo = app.getClass();
        System.out.println("package:" + appInfo.getField("sourceDir").get(app));
        String[] splits = (String[]) appInfo.getField("splitSourceDirs").get(app);
        if (install && splits != null) {
            for (String split : splits) {
                System.out.println("package:" + split);
            }
        }

        Class<?> infoApi = info.getClass();
        String[] names = (String[]) infoApi.getField("requestedPermissions").get(info);
        int[] flags = (int[]) infoApi.getField("requestedPermissionsFlags").get(info);
        if (names == null || flags == null || names.length != flags.length) {
            throw new IllegalStateException("Android did not return Google Phone's requested permission state.");
        }
        int grantedFlag = infoApi.getField("REQUESTED_PERMISSION_GRANTED").getInt(null);
        for (int i = 0; i < names.length; i++) {
            String name = names[i];
            Object definition = permissionInfo(name);
            if (!isPrivilegedPermission(definition)) {
                continue;
            }
            String owner = (String) permissionInfo.getField("packageName").get(definition);
            String policy = "rom";
            if ("android".equals(owner)) {
                policy = dialerPermission(name) ? "allow" : "deny";
            } else if ("com.android.car".equals(owner) || "com.android.car.updatable".equals(owner)
                    || carService.equals(owner)) {
                policy = "deny";
            }
            String granted = (flags[i] & grantedFlag) != 0 ? "granted" : "not-granted";
            System.out.println("permission:" + policy + ":" + name + ":" + granted);
        }
    }

    private void probe() throws Exception {
        Object info = packageInfo("android");
        if (info == null || !isPrivilegedPermission(permissionInfo("android.permission.MODIFY_PHONE_STATE"))
                || isPrivilegedPermission(permissionInfo("android.permission.INTERNET"))) {
            throw new IllegalStateException("Android package or privileged permission metadata is unavailable.");
        }
        printApp(info);
        hasGoogleCertificate(); // A missing package is valid, but the Binder API must resolve.
        System.out.println("probe=ok");
    }

    public static void main(String[] args) throws Exception {
        DialerPackage dialer = new DialerPackage();
        String mode = args.length == 0 ? "diagnose" : args[0];
        String carService = args.length < 2 ? "" : args[1];
        switch (mode) {
            case "install":
            case "diagnose":
                dialer.inspect("install".equals(mode), carService);
                break;
            case "probe":
                dialer.probe();
                break;
            default:
                throw new IllegalArgumentException("Expected install, diagnose, or probe.");
        }
    }
}
