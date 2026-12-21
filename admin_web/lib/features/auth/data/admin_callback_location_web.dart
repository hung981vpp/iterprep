import 'dart:ui_web' as web;

import 'supabase_admin_auth.dart';

void normalizeAdminCallbackLocation() {
  final target = AdminCallback.navigationTarget(Uri.base);
  if (target == null) return;
  const location = web.BrowserPlatformLocation();
  // Replace in place: no reload, new history entry or session-storage changes.
  location.replaceState(location.state, '', target);
}
