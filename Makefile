cleanRun:
	flutter clean
	flutter run

run:
	flutter run

debugApk:
	flutter build apk --debug

profileApk:
	flutter build apk --profile

releaseApk:
	flutter build apk --release

runnerBuild:
	dart run build_runner build -d

analyze:
	flutter analyze --no-pub --fatal-infos --fatal-warnings

test:
	flutter test --no-pub

qa:
	dart run tool/qa_check.dart

# Reminder planning across DST fall-back days (Turkey has no DST, so plain
# `flutter test` never exercises it).
testDst:
	TZ=America/New_York flutter test test/utils/notification_plan_test.dart
	TZ=Europe/Berlin flutter test test/utils/notification_plan_test.dart
