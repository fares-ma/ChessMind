"""Bilingual (AR/EN) dark-matte legal pages for Google Play compliance (/privacy & /delete-account)."""

from __future__ import annotations

_SHARED_CSS = """
  :root {
    --bg: #121316;
    --surface: #1A1C21;
    --border: #2A2E37;
    --text: #ECEFF4;
    --muted: #9BA3B4;
    --accent: #10B981;
    --danger: #F87171;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "Cairo", system-ui, sans-serif;
    background: var(--bg);
    color: var(--text);
    line-height: 1.75;
    padding: 32px 16px 64px;
  }
  .wrap { max-width: 760px; margin: 0 auto; }
  header {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 12px;
    padding-bottom: 20px;
    border-bottom: 1px solid var(--border);
    margin-bottom: 28px;
  }
  .brand { font-weight: 800; font-size: 1.2rem; color: var(--text); text-decoration: none; }
  .brand span { color: var(--accent); }
  .lang-btn {
    background: var(--surface);
    color: var(--text);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 8px 14px;
    cursor: pointer;
    font-weight: 600;
    font-size: 0.9rem;
  }
  .card {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 16px;
    padding: 24px;
    margin-bottom: 18px;
  }
  h1 { font-size: 1.7rem; margin: 0 0 8px; }
  h2 { font-size: 1.15rem; margin: 0 0 10px; color: var(--accent); }
  p, li { color: #D7DCE5; margin: 0 0 10px; font-size: 0.97rem; }
  ul { padding-inline-start: 20px; margin: 6px 0 0; }
  .muted { color: var(--muted); font-size: 0.9rem; }
  a { color: var(--accent); text-decoration: none; }
  a:hover { text-decoration: underline; }
  html[lang="ar"] .en { display: none; }
  html[lang="en"] .ar { display: none; }
  label { display: block; font-size: 0.9rem; color: var(--muted); margin: 12px 0 6px; }
  input[type="email"], input[type="password"] {
    width: 100%;
    background: var(--bg);
    color: var(--text);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 12px 14px;
    font-size: 0.95rem;
  }
  .check-row { display: flex; align-items: flex-start; gap: 10px; margin: 16px 0; }
  .check-row input { margin-top: 5px; width: 18px; height: 18px; }
  button[type="submit"] {
    width: 100%;
    background: #DC2626;
    color: #fff;
    border: none;
    border-radius: 10px;
    padding: 13px 16px;
    font-size: 1rem;
    font-weight: 700;
    cursor: pointer;
  }
  button[type="submit"]:disabled { opacity: 0.55; cursor: not-allowed; }
  .status { margin-top: 14px; font-size: 0.93rem; padding: 12px; border-radius: 10px; display: none; }
  .status.ok { display: block; background: rgba(16,185,129,0.12); border: 1px solid rgba(16,185,129,0.35); color: #A7F3D0; }
  .status.err { display: block; background: rgba(248,113,113,0.12); border: 1px solid rgba(248,113,113,0.35); color: #FECACA; }
  footer { margin-top: 28px; padding-top: 16px; border-top: 1px solid var(--border); display: flex; justify-content: space-between; flex-wrap: wrap; gap: 10px; color: var(--muted); font-size: 0.88rem; }
"""

_LANG_SCRIPT = """
<script>
(() => {
  const htmlEl = document.documentElement;
  const btn = document.getElementById('langToggle');
  btn.addEventListener('click', () => {
    const next = htmlEl.lang === 'ar' ? 'en' : 'ar';
    htmlEl.lang = next;
    htmlEl.dir = next === 'ar' ? 'rtl' : 'ltr';
    btn.textContent = next === 'ar' ? 'English' : 'العربية';
  });
})();
</script>
"""


def render_privacy_html() -> str:
    return f"""<!doctype html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>ChessMind — Privacy Policy / سياسة الخصوصية</title>
  <style>{_SHARED_CSS}</style>
</head>
<body>
  <div class="wrap">
    <header>
      <a class="brand" href="/">Chess<span>Mind</span></a>
      <button id="langToggle" class="lang-btn" type="button">English</button>
    </header>

    <div class="card">
      <h1><span class="ar">سياسة الخصوصية</span><span class="en">Privacy Policy</span></h1>
      <p class="muted">
        <span class="ar">آخر تحديث: ديسمبر 2026 — المطور: م. فارس محمد (chess.digitbox.tech)</span>
        <span class="en">Last updated: December 2026 — Developer: Eng. Fares Mohamed (chess.digitbox.tech)</span>
      </p>
      <p>
        <span class="ar">تطبيق ChessMind مصمم للعمل بشكل أساسي دون إنترنت. لا يحتوي التطبيق على إعلانات، ولا يبيع أو يشارك بياناتك الشخصية مع شركات تسويق أو وسطاء بيانات.</span>
        <span class="en">ChessMind is built offline-first. The app contains no ads and never sells or shares your personal data with advertisers or data brokers.</span>
      </p>
    </div>

    <div class="card">
      <h2><span class="ar">1. البيانات المخزنة على جهازك</span><span class="en">1. Local On-Device Data</span></h2>
      <p>
        <span class="ar">تُحفظ مبارياتك وإعداداتك وتقدمك في التدريب والألغاز محلياً على جهازك فقط ما لم تختر تفعيل حساب المزامنة السحابية الاختياري. المفاتيح والرموز الحساسة (مثل رمز Lichess أو مفتاح الذكاء الاصطناعي الخاص بك) تُشفّر محلياً باستخدام التخزين الآمن للنظام.</span>
        <span class="en">Your games, settings, puzzles, and training progress stay locally on your device unless you choose to create an optional sync account. Sensitive tokens (such as your Lichess token or optional personal AI API key) are stored encrypted via the OS secure keystore.</span>
      </p>
    </div>

    <div class="card">
      <h2><span class="ar">2. الحساب والمزامنة السحابية (اختياري)</span><span class="en">2. Optional Account &amp; Cloud Sync</span></h2>
      <ul>
        <li>
          <span class="ar">عند إنشاء حساب اختياري على chess.digitbox.tech، نجمع فقط: البريد الإلكتروني، والاسم المعروض، وكلمة المرور مشفرة، وبيانات التقدم والمباريات والأندية والأصدقاء التي تختار مزامنتها أو مشاركتها.</span>
          <span class="en">When you optionally register at chess.digitbox.tech, we store only: your email address, display name, a salted password hash, and the progress, games, friends, or club messages you choose to sync or share.</span>
        </li>
        <li>
          <span class="ar">يمكنك حذف حسابك وجميع بياناتك السحابية نهائياً في أي وقت من داخل التطبيق أو عبر صفحة <a href="/delete-account">حذف الحساب</a>.</span>
          <span class="en">You can permanently delete your account and all cloud data at any time from inside the app or via the <a href="/delete-account">Account Deletion page</a>.</span>
        </li>
      </ul>
    </div>

    <div class="card">
      <h2><span class="ar">3. الخدمات الخارجية الاختيارية</span><span class="en">3. Optional Third-Party Services</span></h2>
      <ul>
        <li>
          <span class="ar">Lichess و Chess.com: عند ربط اسم المستخدم أو تسجيل الدخول، يتصل التطبيق مباشرة بواجهات Lichess و Chess.com العامة لجلب مبارياتك وتحليلها، بما في ذلك فحص دوري في الخلفية إذا فعّلت إشعارات المباريات الجديدة.</span>
          <span class="en">Lichess &amp; Chess.com: when you link a username or sign in with OAuth, the app fetches your public games directly from Lichess and Chess.com (including optional periodic background checks when notifications are enabled).</span>
        </li>
        <li>
          <span class="ar">مفتاح الذكاء الاصطناعي الخاص بك: إذا أدخلت مفتاح Gemini أو OpenAI أو Claude اختيارياً، تُرسل بيانات الموقف المطلوب شرحه فقط إلى المزود الذي اخترته مباشرة.</span>
          <span class="en">Personal AI Coach Key (BYOK): if you optionally add a Gemini, OpenAI, or Claude key, only the chess position being explained is sent directly to your chosen provider.</span>
        </li>
      </ul>
    </div>

    <div class="card">
      <h2><span class="ar">4. الأمان والأطفال والتواصل</span><span class="en">4. Security, Children &amp; Contact</span></h2>
      <p>
        <span class="ar">جميع الاتصالات بالسيرفر تتم عبر بروتوكول HTTPS المشفر، ويتم تعطيل النسخ الاحتياطي التلقائي للبيانات الحساسة على أندرويد. لأي استفسار متعلق بالخصوصية أو طلب حذف بيانات، يمكنك التواصل عبر البريد أو صفحة حذف الحساب على chess.digitbox.tech.</span>
        <span class="en">All network traffic uses encrypted HTTPS, and automatic Android cloud backup of sensitive preferences is disabled. For privacy inquiries or deletion requests, please use the deletion page or contact the developer via chess.digitbox.tech.</span>
      </p>
    </div>

    <footer>
      <div><a href="/"><span class="ar">الرئيسية</span><span class="en">Home</span></a> · <a href="/delete-account"><span class="ar">حذف الحساب والبيانات</span><span class="en">Delete Account &amp; Data</span></a></div>
      <div>chess.digitbox.tech</div>
    </footer>
  </div>
  {_LANG_SCRIPT}
</body>
</html>"""


def render_delete_account_html() -> str:
    return f"""<!doctype html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>ChessMind — Delete Account / حذف الحساب</title>
  <style>{_SHARED_CSS}</style>
</head>
<body>
  <div class="wrap">
    <header>
      <a class="brand" href="/">Chess<span>Mind</span></a>
      <button id="langToggle" class="lang-btn" type="button">English</button>
    </header>

    <div class="card">
      <h1><span class="ar">حذف الحساب والبيانات</span><span class="en">Delete Account &amp; Data</span></h1>
      <p>
        <span class="ar">يؤدي حذف حسابك إلى مسح دائم وفوري لبياناتك الشخصية من خوادم ChessMind: الحساب، البريد الإلكتروني، الجلسات، بيانات المزامنة والتقدم، قوائم الأصدقاء، التحديات، المباريات المشتركة، وعضوية الأندية. (يتم استبدال اسمك في سجلات مباريات اللعب الجماعي السابقة بعبارة «لاعب محذوف»).</span>
        <span class="en">Deleting your account permanently removes your personal data from ChessMind servers immediately: your account, email, active sessions, cloud sync progress, friendships, challenges, shared games, and club memberships. (Past multiplayer match records are anonymized as &ldquo;Deleted player&rdquo;.)</span>
      </p>
    </div>

    <div class="card">
      <h2><span class="ar">الطريقة الأولى: من داخل التطبيق</span><span class="en">Option 1: Inside the App</span></h2>
      <ul>
        <li><span class="ar">افتح تطبيق ChessMind وانتقل إلى الملف الشخصي ← الإعدادات ← الحساب.</span><span class="en">Open ChessMind and go to Profile &rarr; Settings &rarr; Account.</span></li>
        <li><span class="ar">اضغط على «حذف الحساب» وأكد الطلب ليتم المسح فوراً من الخادم ومن الجهاز.</span><span class="en">Tap &ldquo;Delete Account&rdquo; and confirm to erase your account immediately.</span></li>
      </ul>
    </div>

    <div class="card">
      <h2><span class="ar">الطريقة الثانية: حذف مباشر من الويب</span><span class="en">Option 2: Delete Directly from the Web</span></h2>
      <p class="muted">
        <span class="ar">سجل الدخول ببريدك وكلمة المرور لتأكيد هويتك وحذف حسابك نهائياً.</span>
        <span class="en">Verify ownership with your email and password to permanently delete your account.</span>
      </p>
      <form id="delForm">
        <label for="email"><span class="ar">البريد الإلكتروني</span><span class="en">Email</span></label>
        <input id="email" name="email" type="email" required autocomplete="email" placeholder="you@example.com" />
        <label for="password"><span class="ar">كلمة المرور</span><span class="en">Password</span></label>
        <input id="password" name="password" type="password" required autocomplete="current-password" />
        <div class="check-row">
          <input id="confirmBox" type="checkbox" required />
          <label for="confirmBox" style="margin:0;color:#D7DCE5;">
            <span class="ar">أدرك أن حذف الحساب نهائي ولا يمكن التراجع عنه، وأوافق على مسح جميع بياناتي السحابية.</span>
            <span class="en">I understand this action is permanent and cannot be undone, and I confirm deleting all my cloud data.</span>
          </label>
        </div>
        <button id="submitBtn" type="submit">
          <span class="ar">حذف حسابي نهائياً</span>
          <span class="en">Permanently Delete My Account</span>
        </button>
        <div id="statusBox" class="status" role="status"></div>
      </form>
    </div>

    <footer>
      <div><a href="/"><span class="ar">الرئيسية</span><span class="en">Home</span></a> · <a href="/privacy"><span class="ar">سياسة الخصوصية</span><span class="en">Privacy Policy</span></a></div>
      <div>chess.digitbox.tech</div>
    </footer>
  </div>
  {_LANG_SCRIPT}
  <script>
  (() => {{
    const form = document.getElementById('delForm');
    const btn = document.getElementById('submitBtn');
    const box = document.getElementById('statusBox');
    const isAr = () => document.documentElement.lang === 'ar';
    function showMsg(ok, text) {{
      box.className = 'status ' + (ok ? 'ok' : 'err');
      box.textContent = text;
    }}
    form.addEventListener('submit', async (e) => {{
      e.preventDefault();
      if (!document.getElementById('confirmBox').checked) return;
      btn.disabled = true;
      box.className = 'status';
      box.textContent = '';
      const email = document.getElementById('email').value.trim();
      const password = document.getElementById('password').value;
      try {{
        const loginRes = await fetch('/v1/auth/login', {{
          method: 'POST',
          headers: {{ 'Content-Type': 'application/json' }},
          body: JSON.stringify({{ email, password }})
        }});
        if (!loginRes.ok) {{
          showMsg(false, isAr() ? 'بيانات الدخول غير صحيحة أو الحساب غير موجود.' : 'Invalid email or password, or account not found.');
          btn.disabled = false;
          return;
        }}
        const loginData = await loginRes.json();
        const token = loginData.token || loginData.access_token || '';
        if (!token) {{
          showMsg(false, isAr() ? 'تعذّر التحقق من الجلسة. حاول مرة أخرى.' : 'Could not verify session. Please try again.');
          btn.disabled = false;
          return;
        }}
        const delRes = await fetch('/v1/account', {{
          method: 'DELETE',
          headers: {{ 'Authorization': 'Bearer ' + token }}
        }});
        if (!delRes.ok) {{
          showMsg(false, isAr() ? 'تعذّر حذف الحساب حالياً. حاول لاحقاً.' : 'Could not delete account right now. Please try again later.');
          btn.disabled = false;
          return;
        }}
        form.reset();
        showMsg(true, isAr() ? 'تم حذف حسابك وجميع بياناتك السحابية نهائياً.' : 'Your account and all associated cloud data have been permanently deleted.');
      }} catch (_) {{
        showMsg(false, isAr() ? 'حدث خطأ في الاتصال بالخادم.' : 'Network error contacting the server.');
        btn.disabled = false;
      }}
    }});
  }})();
  </script>
</body>
</html>"""
