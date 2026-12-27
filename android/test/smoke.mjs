// يشغّل التطبيق في محاكي أندرويد: الترحيب، تعبئة حصة، الحفظ، التنبيه، وبقاء البيانات.
import { _android } from "playwright-core";
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import assert from "node:assert/strict";

const PKG = "com.hamad.jadwali";
const adb = (...a) => execFileSync("adb", a, { maxBuffer: 1 << 26, timeout: 60000 });
const sh = c => adb("shell", c).toString();
const wait = ms => new Promise(r => setTimeout(r, ms));
process.on("uncaughtException", e => {
  console.error(e);
  try { shot("failed"); console.error(sh("dumpsys window | grep -E 'mCurrentFocus|mFocusedApp|mInputMethodTarget'"), sh("logcat -d -t 300 | grep -iE 'ANR in|jadwali|AndroidRuntime' | tail -30")); } catch {}
  process.exit(1);
});
const until = async (what, f) => { for (let i = 0; i < 40; i++) { if (await f()) return; await wait(500); } assert.fail(what); };
mkdirSync("shots", { recursive: true });
const shot = n => writeFileSync(`shots/${n}.png`, adb("exec-out", "screencap", "-p"));

adb("root"); await wait(3000); adb("wait-for-device");
sh("settings put global auto_time 0; settings put global auto_time_zone 0; cmd alarm set-timezone Asia/Riyadh; settings put system screen_off_timeout 1800000");
const clock = t => sh(`date ${t}`);           // MMDDhhmmYYYY.ss
clock("011806502027.00");                     // الإثنين ١٨ يناير ٢٠٢٧، يوم دراسة
try { adb("uninstall", PKG); } catch {}
adb("install", "../app/build/outputs/apk/debug/app-debug.apk");
sh(`pm grant ${PKG} android.permission.POST_NOTIFICATIONS`);

let device;
const open = async () => {
  await device?.close();                      // اتصال جديد: القديم يعيد الصفحة المغلقة
  sh(`am start -W -n ${PKG}/.MainActivity`);
  [device] = await _android.devices();
  const page = await (await device.webView({ pkg: PKG })).page();
  page.setDefaultTimeout(20000);
  return page;
};
let page = await open();
const errors = []; page.on("pageerror", e => errors.push(String(e)));
await until("splash", async () => !(await page.locator(".splash").count()));
await page.fill("#oname", "حمد"); shot("1-welcome");
await page.click("#onext");
let backs = 0;                                // ضغطة أو أكثر: الأولى قد تغلق الكيبورد
while (!(await page.locator("#oname").count()) && backs < 5) { sh("input keyevent BACK"); backs++; await wait(3000); }
console.log("back presses:", backs);
assert.ok(await page.locator("#oname").count(), "back to first page");
await page.click("#onext"); await page.click("[data-role=teacher]"); await page.click("#onext");
await until("onboarding closed", async () => !(await page.locator(".onb").count()));
await page.click("[data-act=clearExamples]");

await page.click("[data-act=settings]");
await page.click("[data-act=addSubject]"); await page.fill("[data-subj]", "لغة إنجليزية");
await page.click("[data-act=addClass]"); await page.fill("[data-cls]", "ثاني ١");
await page.click("[data-notify=notifyStart]");
await wait(5000); shot("2-settings");
assert.ok(await page.locator("[data-notify=notifyStart].on").count(), "notify toggle stays on");
await page.click("[data-act=saveSettings]");
await page.click("[data-mode=week]");
for (const c of ["1-1", "1-2", "0-3", "2-4", "3-5", "4-6"]) { await page.click(`[data-cell="${c}"]`); await page.click("[data-class]"); }
await wait(500); shot("3-week");

await page.click("[data-act=export]"); await wait(700); shot("4-save");
await page.click("[data-act=saveImage]");
await until("image saved", () => sh("ls /sdcard/Pictures").includes("جدول الحصص"));
await page.click("[data-act=export]"); await page.click("[data-act=savePDF]");
await until("pdf picker", () => /documentsui/.test(sh("dumpsys activity activities | grep -i ResumedActivity")));
await wait(5000); shot("5-pdf");
sh("input keyevent BACK"); await wait(1000);
if (!sh("dumpsys activity activities | grep -i ResumedActivity").includes(PKG)) sh("input keyevent BACK");

const armed = () => /#\d+: Alarm\{[^}]*com\.hamad\.jadwali\}/.test(sh("dumpsys alarm"));
assert.ok(armed(), "alarm armed");
clock("011806542027.52");                     // قبل التنبيه (٦:٥٥) بثوانٍ
await until("notification", () => sh("dumpsys notification --noredact").includes("تبدأ حصتك بعد ٥ دقائق"));
sh("cmd statusbar expand-notifications"); await wait(2000); shot("6-notice");
sh("cmd statusbar collapse");

// إعادة تشغيل الجوال تمحو المنبّه: يجب أن يعود وحده.
sh(`am force-stop ${PKG}`);
await until("force-stop clears the alarm", () => !armed());   // النظام يحذفه بعد لحظات
sh(`am broadcast -a android.intent.action.BOOT_COMPLETED --include-stopped-packages -n ${PKG}/.Notices`);
await until("alarm after boot", armed);

page = await open();
await until("splash", async () => !(await page.locator(".splash").count()));
assert.equal(await page.locator(".lesson").count(), 2, "lessons kept after restart");
shot("7-day");
sh("input keyevent HOME"); await wait(1500);
assert.deepEqual(errors, []);
console.log("PASS");
await device.close();
process.exit(0);
