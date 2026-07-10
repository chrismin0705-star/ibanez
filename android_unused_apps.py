#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
안드로이드 미사용 앱 찾기 (ADB 사용)

PC에 USB(또는 무선 디버깅)로 연결된 안드로이드 기기에서
사용자가 설치한 앱의 '마지막 사용 시각'을 조회해,
최근 N개월(기본 3개월)간 사용하지 않은 앱 목록을 표로 출력합니다.

- 읽기 전용입니다. 앱을 삭제하거나 아이콘을 옮기지 않습니다.
- 출력된 목록을 보고 홈 화면에서 직접 정리하거나,
  --disable-suggest 옵션으로 개별 확인용 명령을 함께 출력할 수 있습니다.

사전 준비:
  1. 폰에서 설정 > 개발자 옵션 > USB 디버깅 켜기
  2. PC에 adb 설치 (Android SDK Platform-Tools)
  3. 폰 연결 후 화면에 뜨는 'USB 디버깅 허용' 승인

사용법:
  python android_unused_apps.py                # 3개월 기준
  python android_unused_apps.py --months 6     # 6개월 기준
  python android_unused_apps.py --serial XXXX  # 기기 여러 대 연결 시
"""
import argparse
import re
import subprocess
import sys
from datetime import datetime, timedelta


def adb(args, serial=None):
    cmd = ["adb"]
    if serial:
        cmd += ["-s", serial]
    cmd += args
    try:
        out = subprocess.run(cmd, capture_output=True, text=True,
                             encoding="utf-8", errors="replace", timeout=60)
    except FileNotFoundError:
        sys.exit("adb를 찾을 수 없습니다. Android SDK Platform-Tools를 설치하고 PATH에 추가하세요.\n"
                 "https://developer.android.com/tools/releases/platform-tools")
    if out.returncode != 0:
        sys.exit(f"adb 실행 실패: {' '.join(cmd)}\n{out.stderr.strip()}")
    return out.stdout


def check_device(serial):
    lines = [l for l in adb(["devices"]).splitlines()[1:] if l.strip()]
    devices = [l.split()[0] for l in lines if l.split()[-1] == "device"]
    unauthorized = [l.split()[0] for l in lines if "unauthorized" in l]
    if unauthorized:
        sys.exit("기기가 'unauthorized' 상태입니다. 폰 화면에서 USB 디버깅 허용을 승인하세요.")
    if not devices:
        sys.exit("연결된 기기가 없습니다. USB 케이블과 USB 디버깅 설정을 확인하세요.")
    if serial and serial not in devices:
        sys.exit(f"기기 {serial} 이(가) 연결 목록에 없습니다: {devices}")
    if not serial and len(devices) > 1:
        sys.exit(f"기기가 여러 대 연결되어 있습니다. --serial 로 지정하세요: {devices}")
    return serial or devices[0]


def get_user_packages(serial):
    out = adb(["shell", "pm", "list", "packages", "-3"], serial)
    return {l.strip().removeprefix("package:") for l in out.splitlines() if l.startswith("package:")}


# dumpsys usagestats 출력에서 마지막 사용 시각을 뽑는다.
# 기기/버전에 따라 형식이 달라 두 가지 모두 처리한다:
#   lastTimeUsed="2026-07-09 12:01:02"   (사람이 읽는 형식)
#   lastTimeUsed=1751234567890           (epoch 밀리초)
LINE_RE = re.compile(
    r'package=(?P<pkg>[\w.]+).*?'
    r'lastTime(?:Used|Visible)?="?(?P<ts>[\d\- :]+)"?',
)


def parse_ts(raw):
    raw = raw.strip()
    try:
        if re.fullmatch(r"\d{12,}", raw):
            return datetime.fromtimestamp(int(raw) / 1000)
        return datetime.strptime(raw[:19], "%Y-%m-%d %H:%M:%S")
    except (ValueError, OSError, OverflowError):
        return None


def get_last_used(serial):
    out = adb(["shell", "dumpsys", "usagestats"], serial)
    last = {}
    for line in out.splitlines():
        m = LINE_RE.search(line)
        if not m:
            continue
        ts = parse_ts(m.group("ts"))
        if ts is None or ts.year < 2000:
            continue
        pkg = m.group("pkg")
        if pkg not in last or last[pkg] < ts:
            last[pkg] = ts
    return last


def main():
    ap = argparse.ArgumentParser(description="안드로이드 미사용 앱 찾기 (읽기 전용)")
    ap.add_argument("--months", type=int, default=3, help="미사용 기준 개월 수 (기본 3)")
    ap.add_argument("--serial", help="adb 기기 시리얼 (여러 대 연결 시)")
    args = ap.parse_args()

    serial = check_device(args.serial)
    cutoff = datetime.now() - timedelta(days=args.months * 30)
    print(f"\n=== 기기 {serial} / 기준: {cutoff:%Y-%m-%d} 이후 미사용 앱 ===\n")

    packages = get_user_packages(serial)
    if not packages:
        sys.exit("사용자 설치 앱을 찾지 못했습니다.")
    last_used = get_last_used(serial)

    rows = []
    for pkg in sorted(packages):
        ts = last_used.get(pkg)
        if ts is None:
            rows.append((pkg, None))       # 사용 기록 자체가 없음
        elif ts < cutoff:
            rows.append((pkg, ts))

    if not rows:
        print(f"최근 {args.months}개월간 사용하지 않은 앱이 없습니다.")
        return

    rows.sort(key=lambda r: (r[1] is not None, r[1] or datetime.min))
    width = max(len(r[0]) for r in rows)
    print(f"{'패키지명'.ljust(width)}  마지막 사용")
    print("-" * (width + 20))
    for pkg, ts in rows:
        when = ts.strftime("%Y-%m-%d %H:%M") if ts else "기록 없음"
        print(f"{pkg.ljust(width)}  {when}")

    print(f"\n총 {len(rows)}개. 이 목록은 조회 결과일 뿐, 아무것도 변경하지 않았습니다.")
    print("홈 화면 아이콘은 런처 내부 데이터라 스크립트로 옮길 수 없습니다.")
    print("위 목록을 보면서 홈 화면에서 아이콘을 길게 눌러 '정리된 앱' 폴더로 직접 모으거나,")
    print("설정/Play 스토어의 '사용하지 않는 앱' 보관(아카이브) 기능을 사용하세요.")


if __name__ == "__main__":
    main()
