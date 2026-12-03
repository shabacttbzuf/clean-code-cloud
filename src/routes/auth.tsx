import { createFileRoute, redirect, useNavigate } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { Card, CardContent, CardHeader, CardTitle, CardDescription } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Tabs, TabsList, TabsTrigger, TabsContent } from "@/components/ui/tabs";
import { toast } from "sonner";
import { ChefHat, Loader2 } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { z } from "zod";

export const Route = createFileRoute("/auth")({
  ssr: false,
  beforeLoad: async () => {
    const isRecoveryHash =
      typeof window !== "undefined" &&
      (window.location.search.includes("mode=recovery") ||
        window.location.hash.includes("type=recovery"));
    if (isRecoveryHash) return;
    const { data } = await supabase.auth.getSession();
    if (data.session) throw redirect({ to: "/dashboard" });
  },
  component: AuthPage,
});

const emailSchema = z.string().trim().email({ message: "بريد إلكتروني غير صالح" }).max(255);
const passwordSchema = z
  .string()
  .min(8, { message: "كلمة السر يجب أن تكون 8 أحرف على الأقل" })
  .max(72, { message: "كلمة السر طويلة جداً" });
const nameSchema = z.string().trim().min(2, { message: "الاسم قصير جداً" }).max(100);

function AuthPage() {
  const navigate = useNavigate();
  const [busy, setBusy] = useState(false);

  const [loginEmail, setLoginEmail] = useState("");
  const [loginPassword, setLoginPassword] = useState("");
  const [forgotMode, setForgotMode] = useState(false);
  const [forgotEmail, setForgotEmail] = useState("");
  const [recoveryMode, setRecoveryMode] = useState(() => {
    if (typeof window === "undefined") return false;
    return (
      window.location.search.includes("mode=recovery") ||
      window.location.hash.includes("type=recovery")
    );
  });
  const [recoveryPassword, setRecoveryPassword] = useState("");
  const [recoveryConfirm, setRecoveryConfirm] = useState("");

  const [signupName, setSignupName] = useState("");
  const [signupEmail, setSignupEmail] = useState("");
  const [signupPassword, setSignupPassword] = useState("");

  useEffect(() => {
    const { data: sub } = supabase.auth.onAuthStateChange((event) => {
      if (event === "PASSWORD_RECOVERY") {
        setRecoveryMode(true);
      }
    });
    return () => sub.subscription.unsubscribe();
  }, []);

  async function handleLogin(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    try {
      const email = emailSchema.parse(loginEmail);
      const password = passwordSchema.parse(loginPassword);
      const { data: signIn, error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) throw error;
      // Enterprise: block suspended/frozen/pending accounts, record login for the rest
      if (signIn.user) {
        const { data: prof } = await supabase
          .from("profiles")
          .select("status")
          .eq("id", signIn.user.id)
          .maybeSingle();
        const status = (prof as { status?: string } | null)?.status ?? "active";
        if (status && status !== "active" && status !== "password_expired") {
          await supabase.auth.signOut();
          const msg =
            status === "suspended" ? "الحساب معلّق. تواصل مع المالك."
            : status === "frozen" ? "الحساب مجمّد. تواصل مع المالك."
            : status === "pending_approval" ? "الحساب بانتظار اعتماد المالك."
            : status === "archived" ? "الحساب مؤرشف."
            : "الحساب غير نشط.";
          throw new Error(msg);
        }
        try {
          const { recordLogin } = await import("@/lib/enterprise.functions");
          const loginRecord = await recordLogin({ data: { user_agent: navigator.userAgent } });
          if (loginRecord.login_history_id) {
            sessionStorage.setItem("clean-code-cloud-login-history-id", loginRecord.login_history_id);
          }
        } catch { /* best-effort */ }
      }
      toast.success("مرحباً بك من جديد");
      navigate({ to: "/dashboard" });
    } catch (err) {
      const msg = err instanceof z.ZodError ? err.issues[0].message : err instanceof Error ? err.message : "فشل تسجيل الدخول";
      toast.error(msg);
    } finally {
      setBusy(false);
    }
  }

  async function handleForgotPassword(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    try {
      const email = emailSchema.parse(forgotEmail || loginEmail);
      const { error } = await supabase.auth.resetPasswordForEmail(email, {
        redirectTo: `${window.location.origin}/auth?mode=recovery`,
      });
      if (error) throw error;
      toast.success("تم إرسال رابط استعادة كلمة المرور إلى بريدك الإلكتروني.");
      setForgotMode(false);
    } catch (err) {
      const msg = err instanceof z.ZodError ? err.issues[0].message : err instanceof Error ? err.message : "تعذر إرسال رابط الاستعادة";
      toast.error(msg);
    } finally {
      setBusy(false);
    }
  }

  async function handleRecoverySubmit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    try {
      const nextPassword = passwordSchema.parse(recoveryPassword);
      if (nextPassword !== recoveryConfirm) {
        throw new Error("كلمتا المرور غير متطابقتين");
      }
      const { data: updated, error } = await supabase.auth.updateUser({ password: nextPassword });
      if (error) throw error;
      if (updated.user?.id) {
        try {
          const { updateUserPassword } = await import("@/lib/users.functions");
          await updateUserPassword({ data: { user_id: updated.user.id, new_password: nextPassword } });
        } catch {
          // Session update already succeeded; profile flag sync is best-effort.
        }
      }
      toast.success("تم تحديث كلمة المرور بنجاح.");
      setRecoveryMode(false);
      navigate({ to: "/dashboard" });
    } catch (err) {
      const msg = err instanceof z.ZodError ? err.issues[0].message : err instanceof Error ? err.message : "تعذر تحديث كلمة المرور";
      toast.error(msg);
    } finally {
      setBusy(false);
    }
  }

  async function handleSignup(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    try {
      const email = emailSchema.parse(signupEmail);
      const password = passwordSchema.parse(signupPassword);
      const full_name = nameSchema.parse(signupName);
      const { data, error } = await supabase.auth.signUp({
        email,
        password,
        options: {
          data: { full_name },
          emailRedirectTo: `${window.location.origin}/dashboard`,
        },
      });
      if (error) throw error;
      if (!data.session) {
        toast.success("تم إنشاء الحساب. تحقق من بريدك الإلكتروني لتأكيد الحساب، ثم سجّل الدخول للمتابعة.");
        return;
      }
      toast.success("تم إنشاء الحساب بنجاح");
      navigate({ to: "/onboarding" });
    } catch (err) {
      const msg = err instanceof z.ZodError ? err.issues[0].message : err instanceof Error ? err.message : "فشل إنشاء الحساب";
      toast.error(msg);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="flex min-h-screen items-center justify-center bg-gradient-to-b from-primary/5 to-background p-4">
      <div className="w-full max-w-md">
        <div className="mb-6 flex flex-col items-center gap-2">
          <div className="grid h-14 w-14 place-items-center rounded-2xl bg-primary text-primary-foreground shadow-lg">
            <ChefHat className="h-7 w-7" />
          </div>
          <h1 className="text-xl font-bold">نظام إدارة الأعمال</h1>
        </div>

        <Card>
          <CardHeader>
            <CardTitle>{recoveryMode ? "تعيين كلمة مرور جديدة" : "مرحباً"}</CardTitle>
            <CardDescription>
              {recoveryMode ? "أدخل كلمة المرور الجديدة لإكمال الاستعادة" : "سجّل الدخول أو أنشئ حساباً جديداً للبدء"}
            </CardDescription>
          </CardHeader>
          <CardContent>
            {recoveryMode ? (
              <form onSubmit={handleRecoverySubmit} className="space-y-4">
                <div className="space-y-2">
                  <Label htmlFor="r-password">كلمة السر الجديدة</Label>
                  <Input
                    id="r-password"
                    type="password"
                    required
                    dir="ltr"
                    value={recoveryPassword}
                    onChange={(e) => setRecoveryPassword(e.target.value)}
                    placeholder="8 أحرف على الأقل"
                  />
                </div>
                <div className="space-y-2">
                  <Label htmlFor="r-confirm">تأكيد كلمة السر</Label>
                  <Input
                    id="r-confirm"
                    type="password"
                    required
                    dir="ltr"
                    value={recoveryConfirm}
                    onChange={(e) => setRecoveryConfirm(e.target.value)}
                  />
                </div>
                <div className="flex gap-2">
                  <Button className="flex-1" type="submit" disabled={busy}>
                    {busy ? <Loader2 className="ml-2 h-4 w-4 animate-spin" /> : null}
                    حفظ كلمة المرور
                  </Button>
                  <Button type="button" variant="outline" onClick={() => setRecoveryMode(false)} disabled={busy}>
                    رجوع
                  </Button>
                </div>
              </form>
            ) : (
            <Tabs defaultValue="login">
              <TabsList className="grid w-full grid-cols-2">
                <TabsTrigger value="login">تسجيل الدخول</TabsTrigger>
                <TabsTrigger value="signup">حساب جديد</TabsTrigger>
              </TabsList>

              <TabsContent value="login">
                {forgotMode ? (
                  <form onSubmit={handleForgotPassword} className="space-y-4">
                    <div className="space-y-2">
                      <Label htmlFor="f-email">البريد الإلكتروني للاستعادة</Label>
                      <Input
                        id="f-email"
                        type="email"
                        required
                        dir="ltr"
                        value={forgotEmail}
                        onChange={(e) => setForgotEmail(e.target.value)}
                        placeholder="you@example.com"
                      />
                    </div>
                    <div className="flex gap-2">
                      <Button className="flex-1" type="submit" disabled={busy}>
                        {busy ? <Loader2 className="ml-2 h-4 w-4 animate-spin" /> : null}
                        إرسال رابط الاستعادة
                      </Button>
                      <Button type="button" variant="outline" onClick={() => setForgotMode(false)} disabled={busy}>
                        رجوع
                      </Button>
                    </div>
                  </form>
                ) : (
                <form onSubmit={handleLogin} className="space-y-4">
                  <div className="space-y-2">
                    <Label htmlFor="l-email">البريد الإلكتروني</Label>
                    <Input
                      id="l-email"
                      type="email"
                      required
                      dir="ltr"
                      value={loginEmail}
                      onChange={(e) => setLoginEmail(e.target.value)}
                      placeholder="you@example.com"
                    />
                  </div>
                  <div className="space-y-2">
                    <div className="flex items-center justify-between">
                      <Label htmlFor="l-password">كلمة السر</Label>
                      <button
                        type="button"
                        onClick={() => { setForgotEmail(loginEmail); setForgotMode(true); }}
                        className="text-xs text-primary hover:underline"
                      >
                        نسيت كلمة المرور؟
                      </button>
                    </div>
                    <Input
                      id="l-password"
                      type="password"
                      required
                      dir="ltr"
                      value={loginPassword}
                      onChange={(e) => setLoginPassword(e.target.value)}
                    />
                  </div>
                  <Button className="w-full" type="submit" disabled={busy}>
                    {busy ? <Loader2 className="ml-2 h-4 w-4 animate-spin" /> : null}
                    دخول
                  </Button>
                </form>
                )}
              </TabsContent>

              <TabsContent value="signup">
                <form onSubmit={handleSignup} className="space-y-4">
                  <div className="space-y-2">
                    <Label htmlFor="s-name">الاسم الكامل</Label>
                    <Input
                      id="s-name"
                      required
                      value={signupName}
                      onChange={(e) => setSignupName(e.target.value)}
                      placeholder="محمد أحمد"
                    />
                  </div>
                  <div className="space-y-2">
                    <Label htmlFor="s-email">البريد الإلكتروني</Label>
                    <Input
                      id="s-email"
                      type="email"
                      required
                      dir="ltr"
                      value={signupEmail}
                      onChange={(e) => setSignupEmail(e.target.value)}
                      placeholder="you@example.com"
                    />
                  </div>
                  <div className="space-y-2">
                    <Label htmlFor="s-password">كلمة السر</Label>
                    <Input
                      id="s-password"
                      type="password"
                      required
                      dir="ltr"
                      value={signupPassword}
                      onChange={(e) => setSignupPassword(e.target.value)}
                      placeholder="8 أحرف على الأقل"
                    />
                  </div>
                  <Button className="w-full" type="submit" disabled={busy}>
                    {busy ? <Loader2 className="ml-2 h-4 w-4 animate-spin" /> : null}
                    إنشاء حساب
                  </Button>
                </form>
              </TabsContent>
            </Tabs>
            )}
          </CardContent>
        </Card>
      </div>
    </div>
  );
}
