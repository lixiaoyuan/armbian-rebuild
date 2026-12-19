"""One bounded BLE pairing session for the D-3588 CMCC remote."""
import argparse
from pathlib import Path
import sys
import time

BLUEZ = 'org.bluez'
ADAPTER = '/org/bluez/hci0'
DEVICE = 'org.bluez.Device1'
PROPS = 'org.freedesktop.DBus.Properties'
MANAGER = 'org.freedesktop.DBus.ObjectManager'
HID = '00001812-0000-1000-8000-00805f9b34fb'
NAME = 'CMCC_Voice_Remote'


def choose(devices, fresh, boot):
    candidates = []
    for path, d in devices.items():
        if d.get('Adapter') != ADAPTER or d.get('Name') != NAME:
            continue
        if d.get('Paired') or d.get('Bonded'):
            if boot:
                return 'skip'
            continue
        if path in fresh and (not d.get('UUIDs') or HID in d['UUIDs']):
            candidates.append(path)
    if len(candidates) > 1:
        return 'ambiguous'
    return candidates[0] if candidates else None


def has_input(address, root=Path('/sys/class/input')):
    for dev in root.glob('event*/device'):
        try:
            if (dev / 'uniq').read_text().strip().lower() != address.lower():
                continue
            if [(dev / 'id' / key).read_text().strip() for key in ('bustype', 'vendor', 'product')] == ['0005', '0416', '0300']:
                return True
        except OSError:  # Input devices can disappear during enumeration.
            continue
    return False


def run(boot):
    import dbus
    import dbus.service
    from dbus.mainloop.glib import DBusGMainLoop
    from gi.repository import GLib

    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()

    def interface(path, name):
        return dbus.Interface(bus.get_object(BLUEZ, path, introspect=False), name)

    manager = interface('/', MANAGER)
    adapter = interface(ADAPTER, 'org.bluez.Adapter1')
    agents = interface('/org/bluez', 'org.bluez.AgentManager1')
    loop = GLib.MainLoop()
    fresh = set()
    target = None
    scanning = registered = False
    result = 1
    # With introspection disabled, pass object paths and variants explicitly.
    agent_path = dbus.ObjectPath('/org/d3588/RemoteAgent')

    # Application-local agent only. Never take over the system default agent.
    class Agent(dbus.service.Object):
        @dbus.service.method('org.bluez.Agent1', in_signature='o', out_signature='', sender_keyword='sender')
        def RequestAuthorization(self, device, sender=None):
            if device != target or sender != bus.get_name_owner(BLUEZ):
                raise dbus.DBusException('Unexpected device', name='org.bluez.Error.Rejected')

        @dbus.service.method('org.bluez.Agent1', in_signature='', out_signature='')
        def Cancel(self):
            pass

        @dbus.service.method('org.bluez.Agent1', in_signature='', out_signature='')
        def Release(self):
            pass

    agent = Agent(bus, agent_path)

    def added(path, interfaces):
        if DEVICE in interfaces and 'RSSI' in interfaces[DEVICE]:
            fresh.add(path)

    def changed(name, values, invalidated, path=None):
        if name == DEVICE and 'RSSI' in values:
            fresh.add(path)

    def finish(code, message):
        nonlocal result
        result = code
        print(message, flush=True)
        loop.quit()
        return False

    def failed(error):
        return finish(1, f'Pairing failed: {error}')

    def stop_scan():
        nonlocal scanning
        if scanning:
            adapter.StopDiscovery(timeout=3)
            scanning = False

    def devices():
        return {p: obj[DEVICE] for p, obj in manager.GetManagedObjects(timeout=3).items() if DEVICE in obj}

    def verify():
        try:
            d = devices().get(target, {})
            if (d.get('Paired') and d.get('Bonded') and d.get('Connected') and d.get('ServicesResolved')
                    and HID in d.get('UUIDs', []) and has_input(d['Address'])):
                interface(target, PROPS).Set(DEVICE, 'Trusted', dbus.Boolean(True, variant_level=1), timeout=3)
                return finish(0, 'CMCC remote paired, trusted and ready.')
            if time.monotonic() >= verify_until:
                return finish(1, 'HID input unavailable. Bond retained. Check bluetoothctl info and firmware before reconnecting.')
            return True
        except dbus.DBusException as error:
            return failed(error)

    def paired():
        nonlocal verify_until
        try:
            stop_scan()
            verify_until = time.monotonic() + 12
            if not devices().get(target, {}).get('Connected'):
                interface(target, DEVICE).Connect(reply_handler=lambda: None, error_handler=lambda e: print(e), timeout=10)
            GLib.timeout_add(300, verify)
        except dbus.DBusException as error:
            failed(error)

    def search():
        nonlocal target, since
        try:
            choice = choose(devices(), fresh, boot)
            if choice == 'skip':
                return finish(0, 'Existing CMCC pairing retained.')
            if choice == 'ambiguous':
                return finish(1, 'Multiple CMCC remotes. Put only one into pairing mode and retry.')
            if time.monotonic() >= deadline:
                return finish(0 if boot else 1, 'Scan timed out. Retry with sudo atv pair.')
            if choice != target:
                target, since = choice, time.monotonic()
            # Allow simultaneous advertisements without losing the short pairing window.
            if target and time.monotonic() - since >= 1:
                print('Pairing CMCC remote...', flush=True)
                interface(target, DEVICE).Pair(reply_handler=paired, error_handler=failed, timeout=20)
                return False
            return True
        except dbus.DBusException as error:
            return failed(error)

    ready_until = time.monotonic() + 15
    while ADAPTER not in manager.GetManagedObjects(timeout=3):
        if time.monotonic() >= ready_until:
            raise RuntimeError('No hci0. Check aic-bluetooth.service.')
        time.sleep(0.5)
    if choose(devices(), fresh, boot) == 'skip':
        print('Existing CMCC pairing retained.')
        return 0
    try:
        interface(ADAPTER, PROPS).Set('org.bluez.Adapter1', 'Powered', dbus.Boolean(True, variant_level=1), timeout=5)
        agents.RegisterAgent(agent_path, 'NoInputNoOutput', timeout=3)
        registered = True
        bus.add_signal_receiver(added, 'InterfacesAdded', MANAGER, BLUEZ)
        bus.add_signal_receiver(changed, 'PropertiesChanged', PROPS, BLUEZ, path_keyword='path')
        adapter.SetDiscoveryFilter(dbus.Dictionary({'Transport': 'le', 'RSSI': dbus.Int16(-127)}, signature='sv'), timeout=3)
        adapter.StartDiscovery(timeout=5)
        scanning = True
        print('Scanning for 60 seconds. Put the CMCC remote into pairing mode now.', flush=True)
        deadline = time.monotonic() + 60
        since = verify_until = 0
        GLib.timeout_add(250, search)
        loop.run()
        return result
    finally:
        try:
            stop_scan()
        finally:
            if registered:
                agents.UnregisterAgent(agent_path, timeout=3)
            agent.remove_from_connection()


if __name__ == '__main__':
    import fcntl
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--boot', action='store_true')
    args = parser.parse_args()
    with open('/run/d3588-remote.lock', 'a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            sys.exit('Pairing already running. Check journalctl -fu d3588-remote-pair.')
        try:
            sys.exit(run(args.boot))
        except (Exception, KeyboardInterrupt) as error:
            sys.exit(f'Pairing stopped: {error}')
