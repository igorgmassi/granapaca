-keep class io.github.igorgmassi.granapaca.MainActivity {
    public <init>();
}

-keep class io.github.igorgmassi.granapaca.LocalReminderReceiver {
    public <init>();
    public void onReceive(android.content.Context, android.content.Intent);
}

-keep class io.github.igorgmassi.granapaca.NfceQrScannerHandler {
    public <init>(android.app.Activity, io.flutter.plugin.common.BinaryMessenger);
    public void onMethodCall(io.flutter.plugin.common.MethodCall, io.flutter.plugin.common.MethodChannel$Result);
}
-keep class io.github.igorgmassi.granapaca.NativeFileTransferHandler {
    public <init>(android.app.Activity, io.flutter.plugin.common.BinaryMessenger);
    public void onMethodCall(io.flutter.plugin.common.MethodCall, io.flutter.plugin.common.MethodChannel$Result);
}
-keep class io.github.igorgmassi.granapaca.NativeBiometricAuthHandler {
    public <init>(android.app.Activity, io.flutter.plugin.common.BinaryMessenger);
    public void onMethodCall(io.flutter.plugin.common.MethodCall, io.flutter.plugin.common.MethodChannel$Result);
}
-keep class io.github.igorgmassi.granapaca.NativeLocalNotificationsHandler {
    public <init>(android.app.Activity, io.flutter.plugin.common.BinaryMessenger);
    public void onMethodCall(io.flutter.plugin.common.MethodCall, io.flutter.plugin.common.MethodChannel$Result);
}
-keep class io.github.igorgmassi.granapaca.SensitiveClipboardHandler {
    public <init>(android.app.Activity, io.flutter.plugin.common.BinaryMessenger);
    public void onMethodCall(io.flutter.plugin.common.MethodCall, io.flutter.plugin.common.MethodChannel$Result);
}

-keep class androidx.core.content.FileProvider {
    public <init>();
}

-keep class com.google.zxing.BinaryBitmap {
    public <init>(com.google.zxing.Binarizer);
}
-keep enum com.google.zxing.DecodeHintType {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}
-keep class com.google.zxing.NotFoundException {
    public static com.google.zxing.NotFoundException getNotFoundInstance();
}
-keep class com.google.zxing.PlanarYUVLuminanceSource {
    public <init>(byte[], int, int, int, int, int, int, boolean);
}
-keep class com.google.zxing.common.HybridBinarizer {
    public <init>(com.google.zxing.LuminanceSource);
}
-keep class com.google.zxing.qrcode.QRCodeReader {
    public <init>();
    public com.google.zxing.Result decode(com.google.zxing.BinaryBitmap, java.util.Map);
}
