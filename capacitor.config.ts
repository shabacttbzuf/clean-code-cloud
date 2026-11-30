import type { CapacitorConfig } from "@capacitor/cli";

// Debug-only wrapper for the web application served by Termux on this device.
// Production builds must use the deployed HTTPS origin and must not enable cleartext.
const serverUrl = process.env.CAPACITOR_SERVER_URL?.trim() || "http://127.0.0.1:5173";
const isLocalHttp = /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(serverUrl);

if (serverUrl.startsWith("http://") && !isLocalHttp) {
  throw new Error("Cleartext is allowed only for the local Termux loopback server.");
}

const config: CapacitorConfig = {
  appId: "com.shafiq.restaurantmanagement",
  appName: "نظام إدارة المطاعم",
  webDir: "android-web",
  server: {
    url: serverUrl,
    cleartext: isLocalHttp,
    allowNavigation: ["127.0.0.1", "localhost"],
  },
  android: { allowMixedContent: false },
};

export default config;
