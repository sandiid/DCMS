/// Pure route decisions: no authentication widget or database access.
/// Used by the GoRouter redirect and its unit tests.
String? dcmsRouteRedirect({
  required String path,
  required bool cloudReady,
  required bool signedIn,
}) {
  if (!cloudReady) {
    return path == '/setup' ? null : '/setup';
  }
  if (path == '/setup') return signedIn ? '/' : '/login';
  // Invitation OTP can create a temporary authenticated session before the
  // invited operator finishes setting their password. Never redirect it early.
  if (path == '/cloud/activate') return null;
  if (!signedIn) return path == '/login' ? null : '/login';
  if (path == '/login') return '/';
  return null;
}

/// Choose selected bottom tab based on routes, including nested pages.
/// Dashboard, Charger, Scan, Spare Parts, Account.
int dcmsTabForPath(String path) {
  if (path == '/scan') return 2;
  if (path == '/workshop/parts') return 3;
  if (path.startsWith('/chargers')) return 1;
  if (path == '/account' ||
      path.startsWith('/cloud') ||
      path.startsWith('/legacy') ||
      path == '/backup' ||
      path == '/operators' ||
      path == '/workshop/pending') {
    return 4;
  }
  return 0;
}
