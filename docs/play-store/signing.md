# 업로드 키와 AAB 만들기

업로드 키와 비밀번호는 Peter만 보관합니다. 채팅, 이메일, 저장소에 올리지 않습니다.

## 1. 키 만들기 (한 번만)
Java가 설치된 PC에서 실행하고, 묻는 비밀번호는 비밀번호 관리자에 저장합니다.

    keytool -genkeypair -v -keystore upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000

`upload.jks`는 PC와 별도 저장 장치에 한 부씩 보관합니다.

## 2. GitHub 비밀값 등록
저장소 Settings → Secrets and variables → Actions에 네 개를 넣습니다.

| 이름 | 값 |
|---|---|
| ANDROID_KEYSTORE_BASE64 | `upload.jks`를 base64로 바꾼 글자 (Windows: `certutil -encode upload.jks key.txt` 후 첫 줄과 끝 줄 제외) |
| ANDROID_KEYSTORE_PASSWORD | 키 저장소 비밀번호 |
| ANDROID_KEY_ALIAS | upload |
| ANDROID_KEY_PASSWORD | 키 비밀번호 |

## 3. AAB 만들기
Actions에서 "Play 제출용 AAB"를 실행하고 `play-release-aab`를 내려받아 Play Console에
올립니다. 이 작업은 파일만 만들며 스토어에 올리지 않습니다. 실행 단추는 워크플로가
기본 브랜치(main)에 들어간 뒤에 나타납니다.

Play에 올릴 때마다 `pubspec.yaml` 버전의 `+` 뒤 숫자를 하나 이상 올립니다.
