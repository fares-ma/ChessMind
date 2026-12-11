import '../../core/network/chessmind_api_client.dart';

/// Which account action produced an error — the same server code can mean
/// different things (e.g. `INVALID_CREDENTIALS` on login vs. change-password).
enum AuthAction {
  login,
  register,
  recover,
  emailReset,
  changePassword,
  deleteAccount,
  sync,
}

const _networkCodes = {
  'NETWORK_UNREACHABLE',
  'OFFLINE_COOLDOWN',
  'ENGINE_TIMEOUT',
  'CLIENT_ERROR',
};

/// Turns an API error into a short, localized message for the account screens.
///
/// The server and the HTTP stack return English (and sometimes raw browser)
/// messages such as "Failed to fetch"; those must never reach an Arabic UI, so
/// the message is chosen from the error *code* and the [action] instead.
String authErrorText(
  ChessMindApiError? error, {
  required bool isAr,
  required AuthAction action,
}) {
  String t(String ar, String en) => isAr ? ar : en;

  if (error == null) {
    return t(
      'تعذّر إكمال الطلب. حاول مجدداً.',
      'Something went wrong. Please try again.',
    );
  }

  if (error.isNetworkError || _networkCodes.contains(error.code)) {
    return t(
      'لا يوجد اتصال بالخادم الآن. تحقّق من الإنترنت ثم حاول مجدداً — تقدّمك محفوظ على هذا الجهاز.',
      'Can’t reach the server right now. Check your connection and try again — your progress is safe on this device.',
    );
  }

  switch (error.code) {
    case 'INVALID_CREDENTIALS':
      return switch (action) {
        AuthAction.changePassword => t(
            'كلمة المرور الحالية غير صحيحة.',
            'Your current password is incorrect.',
          ),
        AuthAction.recover => t(
            'البريد الإلكتروني أو كود الاستعادة غير صحيح.',
            'That email and recovery code don’t match.',
          ),
        AuthAction.emailReset => t(
            'كود التحقق غير صحيح أو انتهت صلاحيته. اطلب كوداً جديداً.',
            'That code is wrong or has expired. Request a new one.',
          ),
        _ => t(
            'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
            'That email and password don’t match.',
          ),
      };
    case 'EMAIL_TAKEN':
      return t(
        'هذا البريد مسجّل بالفعل. سجّل الدخول به بدلاً من إنشاء حساب جديد.',
        'This email already has an account. Sign in instead.',
      );
    case 'RATE_LIMITED':
      return t(
        'محاولات كثيرة متتالية. انتظر دقيقة ثم حاول مجدداً.',
        'Too many attempts. Wait a minute and try again.',
      );
    case 'AUTH_INVALID':
    case 'AUTH_MISSING':
      return t(
        'انتهت جلستك. سجّل الدخول من جديد.',
        'Your session has ended. Please sign in again.',
      );
    case 'VALIDATION_ERROR':
      return switch (action) {
        AuthAction.register => t(
            'تحقّق من البريد الإلكتروني واختر كلمة مرور من 8 أحرف على الأقل.',
            'Check the email address and use a password of at least 8 characters.',
          ),
        AuthAction.changePassword || AuthAction.deleteAccount => t(
            'هذا الإجراء متاح للحسابات المسجّلة بالبريد فقط.',
            'This is only available for email accounts.',
          ),
        _ => t(
            'تحقّق من البيانات المدخلة ثم حاول مجدداً.',
            'Please check what you entered and try again.',
          ),
      };
  }

  if (error.httpStatus >= 500) {
    return t(
      'الخادم غير متاح حالياً. حاول بعد قليل.',
      'The server is unavailable right now. Try again shortly.',
    );
  }
  return t(
    'تعذّر إكمال الطلب. حاول مجدداً.',
    'Something went wrong. Please try again.',
  );
}
