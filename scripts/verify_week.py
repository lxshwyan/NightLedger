"""Read-only cross-check of archived battery nights against pmset. Prints no app or device names."""
import argparse
from datetime import date, datetime, timedelta
import json
from pathlib import Path
import plistlib
import re
import subprocess

DOMAIN = 'app.nightledger.desktop'
ROOT = Path.home() / 'Library/Application Support' / DOMAIN / 'History'
EPOCH = 978307200
EVENT = re.compile(r'^(.{25})\s+(Sleep|Wake|DarkWake|Start)\s+(.+)$')
CHARGE = re.compile(r'Using (Batt|AC)\s+\(Charge:\s*(\d+)%\)', re.I)


def system_nights(lines):
    """Reconstruct power samples independently of the app, without reading process assertions."""
    current = None
    for line in lines:
        match = EVENT.match(line)
        if not match:
            continue
        stamp, kind, detail = match.groups()
        if kind == 'Wake' and detail.startswith('Requests'):
            continue
        lid = kind == 'Sleep' and "'Clamshell Sleep'" in detail
        if lid or kind == 'Start':
            current = None
        if not lid and current is None:
            continue
        charge = CHARGE.search(detail)
        if not charge or int(charge[2]) > 100:
            if kind == 'Wake':
                current = None
            continue
        t = int(datetime.strptime(stamp, '%Y-%m-%d %H:%M:%S %z').timestamp()) - EPOCH
        ac = charge[1].upper() == 'AC'
        if lid and not ac:
            current = dict(start=t, samples=[], wakes=[], sawCharger=False)
        if current is None:
            continue
        if current['samples'] and current['samples'][-1]['date'] > t:
            current = None
            continue
        current['samples'].append(dict(date=t, level=int(charge[2])))
        if kind == 'DarkWake':
            current['wakes'].append(dict(date=t, wireless='wifibt' in detail.lower()))
        if kind == 'Wake':
            current['end'] = t
            if t - current['start'] >= 60:
                yield current
            current = None
        elif ac:
            current['sawCharger'] = True


def by_day(rows, deleted):
    result = {}
    for r in rows:
        a, b = r['start'], r['end']
        start, end = [datetime.fromtimestamp(t + EPOCH) for t in (a, b)]
        if a in deleted or not 7200 <= b-a <= 86400 or end.hour >= 12:
            continue
        if start.date() == end.date() and start.hour >= 6:
            continue
        prior = result.get(end.date())
        if not prior or b-a > prior['end']-prior['start']:
            result[end.date()] = r
    return result


def rule_status(name, r, events, receipts):
    a, b = r['start'], r['end']
    observed = [(e['time']-EPOCH, e['result']) for e in events if e['radio'] == name
                and a-60 <= e['time']-EPOCH <= b+120]
    failed = sorted({v for _, v in observed if v in ('stillOn','restoreFailed','closeFailed','unknown')})
    if failed:
        return '+'.join(failed)
    closed = [t for t, v in observed if v in ('closed','retryClosed') and abs(t-a) <= 60]
    restored = [(t, v) for t, v in observed if v in ('alreadyOn','restored') and b-10 <= t <= b+120]
    if not closed:
        if restored or any(v in ('closed','retryClosed') for _, v in observed):
            return '关闭时间待核对'
        flags = {v for t, v in observed if abs(t-a) <= 60}
        if flags == {'disabled'}:
            return '未启用'
        if flags == {'skipped'}:
            return '跳过'
        return '无执行证据'
    if len(restored) != 1 or len(closed) != 1:
        return '恢复缺失或事件重复'
    when, state = restored[0]
    if name == 'bluetooth':
        near = [item for item in receipts if abs(item['off']-closed[0]) < 5]
        if len(near) != 1 or abs((near[0].get('restored') or 0)-when) >= 5 or (
                near[0].get('alreadyOn') != (state == 'alreadyOn')):
            return '蓝牙归档不一致'
    return '已关闭后恢复' if state == 'restored' else '已关闭，开盖时已开启'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--until', type=date.fromisoformat, default=date.today())
    parser.add_argument('--since', type=date.fromisoformat)
    args = parser.parse_args()
    start = args.since or args.until-timedelta(days=6)
    days = (min(date.today(), args.until)-start).days+1
    index_path = ROOT / 'index-v1.json'
    index = json.loads(index_path.read_text()) if index_path.exists() else {}
    deleted = set(index.get('deleted', []))
    archive = by_day((json.loads(p.read_text()) for p in (ROOT/'sessions').glob('*.json')), deleted)
    prefs = plistlib.loads(subprocess.check_output(['/usr/bin/defaults','export',DOMAIN,'-']))
    events = json.loads(prefs.get('rules.recent', b'{}')).get('events', [])
    print('当前蓝牙规则', bool(prefs.get('rule')), 'Wi-Fi 规则', bool(prefs.get('wifi.enabled')),
          '有待恢复项', bool(prefs.get('restore') or prefs.get('wifi.restore')))
    with subprocess.Popen(['/usr/bin/pmset','-g','log'], stdout=subprocess.PIPE, text=True, errors='replace') as proc:
        raw = by_day(system_nights(proc.stdout), deleted)
    if proc.returncode:
        raise RuntimeError('pmset unavailable')
    passed = 0
    for i in range(days):
        day = start+timedelta(days=i)
        r, saved = raw.get(day), archive.get(day)
        if not r:
            print(day, '缺系统日志，无法复核' if saved else '无完整夜间样本')
            continue
        fields = [k for k in r if saved and saved.get(k) != r[k]]
        if not saved:
            status = '缺归档'
        elif fields:
            status = '不一致 ' + ','.join(fields)
        elif r['sawCharger'] or r['samples'][0]['level'] < r['samples'][-1]['level']:
            status = '接电或回升，不计入耗电验证'
        else:
            status = '一致'
            passed += 1
        radio = [name+'='+rule_status(name,r,events,index.get('radio',[])) for name in ('bluetooth','wifi')]
        print(day, status, '%d%%→%d%%' % (r['samples'][0]['level'],r['samples'][-1]['level']),
              '唤醒',len(r['wakes']),*radio)
    print('可复核且一致的耗电记录', passed, '/', max(0,days), '晚')


if __name__ == '__main__':
    main()
