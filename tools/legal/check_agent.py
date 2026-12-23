"""Q-F3. Keep the development copy out of a deliverable release."""
from pathlib import Path
import sys
from zipfile import ZipFile, BadZipFile


def check(path):
    with ZipFile(path) as archive:
        files = [item for item in archive.namelist() if item.endswith('.abc')]
        if 'ets/modules.abc' not in files or len(set(files)) != len(files):
            raise ValueError('ets/modules.abc')
        draft = (b'agent.draft.consent.title', b'agent.draft.consent.pending',
                 b'agent.draft.withdraw.confirm_body')
        for name in files:
            data = archive.read(name)
            if any(key in data for key in draft):
                return False
        return True


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit('usage: check_agent.py Release.hap')
    try:
        if not check(Path(sys.argv[1])):
            sys.exit('BLOCKED AI 服务单独同意或撤回弹窗仍使用草稿，请先按 Q-F3 定稿并更新契约字典')
    except (BadZipFile, ValueError, OSError, KeyError, RuntimeError) as error:
        sys.exit('BLOCKED 无法核验 AI 同意文案 ' + type(error).__name__)
    print('PASS 未检出已知 AI 同意弹窗草稿键，法务审定仍需单独核实')
