import importlib.util
from pathlib import Path
import tempfile
import unittest

src = Path(__file__).resolve().parents[2] / 'userpatches/extensions/rkx-remote/pair.py'
spec = importlib.util.spec_from_file_location('remote', src)
r = importlib.util.module_from_spec(spec)
spec.loader.exec_module(r)
A = '/org/bluez/hci0/dev_A'
B = '/org/bluez/hci0/dev_B'
remote = dict(Name='CMCC_Voice_Remote', Address='AA:BB:CC:DD:EE:FF', Adapter='/org/bluez/hci0')


class PairTests(unittest.TestCase):
    def test_existing_bond_skips_boot_only(self):
        devices = {A: dict(remote, Bonded=True), B: remote}
        self.assertEqual(r.choose(devices, {B}, True), 'skip')
        self.assertEqual(r.choose(devices, {A, B}, False), B)
        self.assertIsNone(r.choose(devices, {A}, False))

    def test_ignore_cache_alias_wrong_adapter_and_non_hid(self):
        for props in [dict(Name='other', Alias=remote['Name']), dict(Adapter='/org/bluez/hci1'),
                      dict(UUIDs=['unrelated']), dict(Paired=True)]:
            self.assertIsNone(r.choose({A: {**remote, **props}}, {A}, False))
        self.assertIsNone(r.choose({A: remote}, set(), True))
        self.assertEqual(r.choose({A: dict(remote, UUIDs=[r.HID])}, {A}, True), A)

    def test_ambiguous(self):
        self.assertEqual(r.choose({A: remote, B: remote}, {A, B}, True), 'ambiguous')

    def test_require_same_input_address_and_product(self):
        with tempfile.TemporaryDirectory() as root:
            dev = Path(root) / 'event3/device'
            (dev / 'id').mkdir(parents=True)
            for k, v in [('bustype', '0005'), ('vendor', '0416'), ('product', '0300')]:
                (dev / 'id' / k).write_text(v + '\n')
            self.assertFalse(r.has_input(remote['Address'], Path(root)))
            (dev / 'uniq').write_text(remote['Address'].lower())
            self.assertTrue(r.has_input(remote['Address'], Path(root)))
            self.assertFalse(r.has_input('11:22:33:44:55:66', Path(root)))
            (dev / 'id/product').write_text('0301')
            self.assertFalse(r.has_input(remote['Address'], Path(root)))


class SessionTests(unittest.TestCase):
    def session(self, mode, boot=True):
        from unittest.mock import MagicMock, patch
        import sys
        dbus = MagicMock()
        dbus.service.Object = type('Object', (), {'__init__': lambda self, *a: None,
                                                  'remove_from_connection': lambda self: None})
        dbus.service.method.side_effect = lambda *a, **kw: lambda fn: fn
        dbus.Boolean.side_effect = lambda value, variant_level=0: (value, variant_level)
        dbus.ObjectPath.side_effect = lambda path: path
        dbus.DBusException = RuntimeError
        api = dbus.Interface.return_value
        bus = dbus.SystemBus.return_value
        glib = MagicMock()
        loop = glib.MainLoop.return_value
        queue = []
        now = [0]
        device = dict(remote, Bonded=mode == 'bound')
        api.GetManagedObjects.return_value = {r.ADAPTER: {}, A: {r.DEVICE: device}}

        def pair(**kw):
            if mode == 'reject':
                kw['error_handler'](RuntimeError('rejected'))
                return
            device.update(Bonded=True, Paired=True, ServicesResolved=True, UUIDs=[r.HID])
            kw['reply_handler']()

        def run():
            if mode != 'timeout':
                bus.add_signal_receiver.call_args_list[1].args[0](r.DEVICE, {'RSSI': -50}, [], path=A)
            while not loop.quit.called:
                now[0] += 0.25
                self.assertLess(now[0], 65)
                fn = queue.pop(0)
                if fn():
                    queue.append(fn)

        api.Pair.side_effect = pair
        api.Connect.side_effect = lambda **kw: device.update(Connected=True)
        loop.run.side_effect = run
        glib.timeout_add.side_effect = lambda ms, fn: queue.append(fn)
        modules = {'dbus': dbus, 'dbus.service': dbus.service, 'dbus.mainloop.glib': MagicMock(),
                   'gi.repository': MagicMock(GLib=glib)}
        with patch.dict(sys.modules, modules), patch.object(r.time, 'monotonic', lambda: now[0]), \
                patch.object(r, 'has_input', return_value=mode != 'missing'):
            result = r.run(boot)
        if mode != 'bound':
            api.StopDiscovery.assert_called_once()
            api.UnregisterAgent.assert_called_once()
            dbus.ObjectPath.assert_called_once_with('/org/d3588/RemoteAgent')
            for call in api.Set.call_args_list:
                self.assertEqual(call.args[2], (True, 1))
        return result, api

    def test_boot_skip(self):
        status, api = self.session('bound')
        self.assertEqual(status, 0)
        api.StartDiscovery.assert_not_called()
        api.Pair.assert_not_called()

    def test_pair_connect_and_trust(self):
        status, api = self.session('success')
        self.assertEqual(status, 0)
        api.Connect.assert_called_once()
        self.assertEqual(api.Set.call_args.args, (r.DEVICE, 'Trusted', (True, 1)))

    def test_failure_never_trusts_or_removes(self):
        for mode in ['missing', 'reject']:
            status, api = self.session(mode)
            self.assertEqual(status, 1)
            self.assertEqual(api.Set.call_count, 1)  # Only Powered
            api.RemoveDevice.assert_not_called()

    def test_timeout(self):
        for boot in [False, True]:
            status, api = self.session('timeout', boot)
            self.assertEqual(status, 0 if boot else 1)
            api.Pair.assert_not_called()


if __name__ == '__main__':
    unittest.main()
