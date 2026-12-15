import 'package:flutter_test/flutter_test.dart';
import 'package:nogorcar/core/app_model.dart';

void main() {
  test('AppModel defaults to home and navigates', () {
    final model = AppModel();
    expect(model.currentRoute, AppRoute.home);
    expect(model.isLoggedIn, isFalse);
    model.go(AppRoute.myApplications);
    expect(model.currentRoute, AppRoute.myApplications);
    model.goHome();
    expect(model.currentRoute, AppRoute.home);
  });

  test('AppModel back handler is invoked first', () {
    final model = AppModel();
    var called = false;
    model.pushBackHandler(() {
      called = true;
      return true;
    });
    expect(model.handleBack(), isTrue);
    expect(called, isTrue);
    model.popBackHandler(model.handleBack);
  });
}
