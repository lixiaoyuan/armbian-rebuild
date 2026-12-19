"""Stage the pinned Android headers and local ABI declarations."""
from pathlib import Path
import shutil


def download(downloads):
    """The header snapshot is tracked in the repository; nothing to download."""


def prepare(downloads, sdk):
    here = Path(__file__).resolve().parent
    # Android 16/AOSP headers are part of the fixed build inputs. Local shims
    # stage last so generated interfaces and private declarations take precedence.
    shutil.copytree(here / 'aosp/deps', sdk / 'lab/deps', dirs_exist_ok=True)
    shutil.copytree(here / 'aosp/c2', sdk / 'lab/c2', dirs_exist_ok=True)
    shutil.copytree(here / 'aosp/inc', sdk / 'inc', dirs_exist_ok=True)
    shutil.copytree(here / 'include', sdk / 'inc', dirs_exist_ok=True)
    (sdk / 'lab/abi.h').write_text('#include <__config_site>\n'
                                   '#undef _LIBCPP_ABI_NAMESPACE\n'
                                   '#define _LIBCPP_ABI_NAMESPACE __1\n')
