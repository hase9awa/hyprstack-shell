#!/usr/bin/env python3
"""VPN startup regression tests; no tunnel, installed profile or service is changed."""
import errno
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'shell/assets'))
import vpn


class VpnStartupTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='hs-vpn-startup-')
        self.root = Path(self.temporary.name)
        self.environment = patch.object(vpn, 'ROOT', self.root)
        self.environment.start()
        self.core = self.root / 'core'
        self.core.touch()
        self.profile = {'id': 'test', 'name': 'Fixture', 'type': 'vless', 'engine': 'xray',
                        'outbound': {'protocol': 'freedom'}}
        self.model = {'profiles': [self.profile], 'selectedProfile': 'test', 'mode': 'proxy', 'route': 'all'}

    def tearDown(self):
        self.environment.stop()
        self.temporary.cleanup()

    def test_connection_status_tracks_process_identity_without_loading_profiles(self):
        with patch.object(vpn, 'model', side_effect=AssertionError('unexpected profile read')), \
             patch.object(vpn, 'binary', side_effect=AssertionError('unexpected core lookup')):
            self.assertFalse(vpn.dispatch('connection-status', {})['coreRunning'])
            session = {'mode': 'proxy', 'pid': os.getpid(), 'start': vpn.proc_start(os.getpid()),
                       'name': 'Local fixture', 'socksPort': 42080}
            vpn.atomic_json(self.root / 'process.json', session)
            state = vpn.dispatch('connection-status', {})
            self.assertTrue(state['connected'] and state['coreRunning'])
            self.assertEqual((state['server'], state['socksPort']), ('Local fixture', 42080))
            check = [sys.executable, '-S', str(Path(vpn.__file__).with_name('vpn_status.py'))]
            env = dict(os.environ, HYPRSTACK_VPN_STATE=str(self.root))
            self.assertEqual(json.loads(subprocess.check_output(check, env=env)), state)
            vpn.atomic_json(self.root / 'process.json', dict(session, start='stale'))
            self.assertFalse(vpn.dispatch('connection-status', {})['connected'])
            self.assertFalse(json.loads(subprocess.check_output(check, env=env))['coreRunning'])

    def test_country_cache_uses_each_profile_without_changing_connection_or_installing(self):
        before = json.loads(json.dumps(self.model))
        with patch.object(vpn, 'model', return_value=self.model), patch.object(vpn, 'binary', return_value=self.core), \
             patch.object(vpn, 'latency', return_value='FI') as probe, patch.object(vpn, 'service') as service, \
             patch.object(vpn, 'install') as install:
            self.assertEqual(vpn.locations(), {'test':'FI'})
            self.assertEqual(vpn.locations(), {'test':'FI'})
            probe.assert_called_once_with(self.profile, location=True)
            service.assert_not_called(); install.assert_not_called()
            self.assertEqual(self.model, before)
            self.profile['outbound']['tag'] = 'changed'
            self.assertEqual(vpn.cached_locations(self.model['profiles']), {})
            probe.return_value = 'DE'
            self.assertEqual(vpn.locations(), {'test':'DE'})

    def test_named_flags_need_no_network_and_all_profiles_are_included(self):
        self.model['profiles'] = [dict(self.profile,id=str(i),name='🇫🇷 Server '+str(i)) for i in range(12)]
        with patch.object(vpn, 'model', return_value=self.model), patch.object(vpn, 'latency') as probe:
            self.assertEqual(vpn.locations(), {str(i):'FR' for i in range(12)})
            probe.assert_not_called()

    def test_failed_location_lookups_are_cached_and_optional_cache_corruption_is_ignored(self):
        (self.root/'locations.json').write_text('[]')
        self.assertEqual(vpn.cached_locations([self.profile]), {})
        with patch.object(vpn, 'model', return_value=self.model), patch.object(vpn, 'binary', return_value=self.core), \
             patch.object(vpn, 'latency', side_effect=vpn.VpnError('offline')) as probe:
            self.assertEqual(vpn.locations(), {})
            self.assertEqual(vpn.locations(), {})
            self.assertEqual(probe.call_count,1)

    def test_busy_tcp_ports_choose_distinct_free_ports(self):
        with socket.socket() as socks, socket.socket() as http:
            socks.bind(('127.0.0.1', 0))
            http.bind(('127.0.0.1', 0))
            occupied = {'socksPort': socks.getsockname()[1], 'httpPort': http.getsockname()[1]}
            chosen = vpn.proxy_ports(occupied)
            self.assertFalse(set(chosen.values()) & set(occupied.values()))
            self.assertNotEqual(chosen['socksPort'], chosen['httpPort'])
            # Allocation must release all reservations before the core starts.
            with socket.socket() as tcp, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
                tcp.bind(('127.0.0.1', chosen['socksPort']))
                udp.bind(('127.0.0.1', chosen['socksPort']))

    def test_socks_also_avoids_a_busy_udp_port(self):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as occupied:
            occupied.bind(('127.0.0.1', 0))
            port = occupied.getsockname()[1]
            chosen = vpn.proxy_ports({'socksPort': port, 'httpPort': port})
            self.assertNotEqual(chosen['socksPort'], port)
            self.assertNotEqual(chosen['socksPort'], chosen['httpPort'])

    def test_both_cores_receive_selected_ports(self):
        for engine in ('xray', 'sing-box'):
            config = vpn.configuration(dict(self.profile, engine=engine), port=41234, http_port=41235)
            key = 'port' if engine == 'xray' else 'listen_port'
            self.assertEqual([i[key] for i in config['inbounds']], [41234, 41235])

    def test_ready_probes_the_session_port(self):
        with socket.socket() as listener:
            listener.bind(('127.0.0.1', 0))
            listener.listen()
            listener.settimeout(2)
            def handshake():
                with listener.accept()[0] as stream:
                    stream.settimeout(2)
                    if stream.recv(3) == b'\x05\x01\x00':
                        stream.sendall(b'\x05\x00')
            worker = threading.Thread(target=handshake, daemon=True)
            worker.start()
            with patch.object(vpn, 'connection_status', return_value={'connected': True, 'socksPort': listener.getsockname()[1]}):
                self.assertTrue(vpn.ready())
            worker.join(timeout=2)
            self.assertFalse(worker.is_alive())

    def test_tun_dns_uses_ipv4_without_a_physical_ipv6_route(self):
        with patch.object(vpn, 'direct_ipv6_available', return_value=False), \
             patch.object(vpn, 'routing_rules', return_value={'domain_suffix': ['ru']}):
            for route in ('all', 'bypass-ru'):
                config = vpn.configuration(self.profile, mode='tun', route=route)
                tun = next(i for i in config['inbounds'] if i['tag'] == 'tun')
                self.assertTrue(tun['settings']['autoSystemDnsToGateway'])
                self.assertEqual(config['dns']['queryStrategy'], 'UseIPv4')
                self.assertEqual(config['routing']['rules'][0],
                    {'type': 'field', 'inboundTag': ['tun'], 'port': 53, 'outboundTag': 'dns'})

    def test_real_ipv6_connectivity_keeps_dual_stack_dns(self):
        with patch.object(vpn, 'direct_ipv6_available', return_value=True):
            config = vpn.configuration(self.profile, mode='tun')
        self.assertEqual(config['dns']['queryStrategy'], 'UseIP')

    def test_missing_old_kernel_module_has_a_restart_message(self):
        with patch.object(vpn.os, 'open', side_effect=OSError(errno.ENODEV, 'No such device')), \
             patch.object(Path, 'is_dir', return_value=False):
            self.assertIn('Restart the system', vpn.tun_error())

    def test_tun_failure_does_not_restart_or_overwrite_a_session(self):
        self.model['mode'] = 'tun'
        old = {'mode': 'proxy', 'socksPort': 41234, 'httpPort': 41235}
        vpn.atomic_json(self.root / 'session.json', old)
        with patch.object(vpn, 'binary', return_value=self.core), \
             patch.object(vpn, 'can_tun', return_value=True), \
             patch.object(vpn, 'dns_authorized', return_value=True), \
             patch.object(vpn, 'tun_error', return_value='Restart the system'), \
             patch.object(vpn, 'service') as service:
            with self.assertRaisesRegex(vpn.VpnError, 'Restart the system'):
                vpn.connect(self.model)
        service.assert_not_called()
        self.assertEqual(vpn.read_json(self.root / 'session.json'), old)
        self.assertFalse((self.root / 'config.json').exists())

    def test_connect_persists_ports_and_failure_restores_them(self):
        old = {'mode': 'proxy', 'socksPort': 41234, 'httpPort': 41235}
        old_config = {'fixture': 'previous configuration'}
        vpn.atomic_json(self.root / 'session.json', old)
        vpn.atomic_json(self.root / 'config.json', old_config)
        ports = {'socksPort': 41236, 'httpPort': 41237}
        with patch.object(vpn, 'binary', return_value=self.core), \
             patch.object(vpn, 'status', return_value={'connected': False}), \
             patch.object(vpn, 'proxy_ports', return_value=ports), \
             patch.object(vpn.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0)), \
             patch.object(vpn, 'service') as service, \
             patch.object(vpn, 'ready', return_value=True) as ready:
            vpn.connect(self.model)
            session = vpn.read_json(self.root / 'session.json')
            self.assertEqual({k: session[k] for k in ports}, ports)
            config = vpn.read_json(self.root / 'config.json')
            self.assertEqual([i['port'] for i in config['inbounds']], list(ports.values()))
            ready.side_effect = vpn.VpnError('Fixture startup failure')
            with self.assertRaisesRegex(vpn.VpnError, 'Fixture startup failure'):
                vpn.connect(self.model)
            self.assertEqual(vpn.read_json(self.root / 'session.json'), session)
            self.assertEqual(vpn.read_json(self.root / 'config.json'), config)
            self.assertEqual(service.call_args.args, ('stop',))

    def test_user_exceptions_are_direct_for_both_cores_and_routes(self):
        entries = ['Example.COM', 'https://sub.example.org/path', '=Exact.Test', '10.0.0.7', '2001:0db8::1']
        suffixes = {'example.com', 'sub.example.org'}
        russian = {'domain_suffix': ['ru'], 'ip_cidr': ['91.0.0.0/8']}
        with patch.object(vpn, 'direct_ipv6_available', return_value=True), \
             patch.object(vpn, 'routing_rules', return_value=russian):
            for engine in ('sing-box', 'xray'):
                for route in ('all', 'bypass-ru'):
                    with self.subTest(engine=engine, route=route):
                        config = vpn.configuration(dict(self.profile, engine=engine), route=route, exceptions=entries)
                        if engine == 'sing-box':
                            direct = [r for r in config['route']['rules'] if r.get('outbound') == 'direct']
                            domains = {d for r in direct for d in r.get('domain_suffix', [])}
                            addresses = {a for r in direct for a in r.get('ip_cidr', [])}
                            full = {d for r in direct for d in r.get('domain', [])}
                            self.assertTrue(suffixes <= domains)
                            self.assertTrue({'91.0.0.0/8'} <= addresses if route == 'bypass-ru' else '91.0.0.0/8' not in addresses)
                            self.assertIn('exact.test', full)
                            self.assertTrue(any(r.get('server') == 'direct-resolver'
                                                and 'example.com' in r.get('domain_suffix', [])
                                                for r in config['dns']['rules']))
                            resolvers = [s for s in config['dns']['servers'] if s['tag'] == 'direct-resolver']
                            self.assertEqual(len(resolvers), 1)
                            self.assertNotIn('detour', resolvers[0])
                        else:
                            direct = [r for r in config['routing']['rules'] if r.get('outboundTag') == 'direct']
                            domains = {d for r in direct for d in r.get('domain', [])}
                            addresses = {a for r in direct for a in r.get('ip', [])}
                            self.assertTrue({'domain:example.com', 'domain:sub.example.org', 'full:exact.test'} <= domains)
                            self.assertTrue({'91.0.0.0/8'} <= addresses if route == 'bypass-ru' else '91.0.0.0/8' not in addresses)
                            resolver = config['dns']['servers'][0]
                            self.assertTrue(resolver['address'].startswith('https+local://'))
                            self.assertEqual(set(resolver['domains']),
                                             {'domain:example.com', 'domain:sub.example.org', 'full:exact.test'})
                            self.assertTrue(config['dns']['disableFallbackIfMatch'])
                        self.assertTrue({'10.0.0.7/32', '2001:db8::1/128'} <= addresses)
                        self.assertEqual('domain:ru' in domains or 'ru' in domains, route == 'bypass-ru')

    def test_direct_exceptions_precede_ipv6_fallback_and_resolve_directly(self):
        for engine in ('sing-box', 'xray'):
            with self.subTest(engine=engine):
                with patch.object(vpn, 'direct_ipv6_available', return_value=False), \
                     patch.object(vpn, 'routing_rules', return_value={}):
                    config = vpn.configuration(dict(self.profile, engine=engine), mode='tun',
                                               route='all', exceptions=['example.com', '2001:db8::/32'])
                if engine == 'sing-box':
                    rules = config['route']['rules']
                    direct = next(i for i, r in enumerate(rules)
                                  if r.get('outbound') == 'direct' and r.get('ip_cidr') == ['2001:db8::/32'])
                    fallback = next(i for i, r in enumerate(rules)
                                    if r.get('outbound') == 'vpn' and r.get('ip_version') == 6)
                    self.assertLess(direct, fallback)
                    self.assertGreater(next(i for i, r in enumerate(rules)
                                            if r.get('domain_suffix') == ['example.com']), fallback)
                    self.assertTrue(any(r.get('domain_suffix') == ['example.com'] and r.get('query_type') == ['AAAA']
                                        for r in config['dns']['rules']))
                    self.assertTrue(any(r.get('server') == 'direct-resolver'
                                        and r.get('domain_suffix') == ['example.com']
                                        for r in config['dns']['rules']))
                else:
                    rules = config['routing']['rules']
                    direct = next(i for i, r in enumerate(rules)
                                  if r.get('outboundTag') == 'direct' and '2001:db8::/32' in r.get('ip', []))
                    fallback = next(i for i, r in enumerate(rules)
                                    if r.get('outboundTag') == 'vpn' and '::/0' in r.get('ip', []))
                    self.assertLess(direct, fallback)
                    self.assertGreater(next(i for i, r in enumerate(rules)
                                            if 'domain:example.com' in r.get('domain', [])), fallback)
                    self.assertEqual(config['dns']['servers'][0]['domains'], ['domain:example.com'])
                    self.assertTrue(config['dns']['servers'][0]['address'].startswith('https+local://'))

    def test_exceptions_validate_domains_and_networks(self):
        self.assertEqual(vpn.normalize_exception('https://пример.рф./page'), 'xn--e1afmkfd.xn--p1ai')
        self.assertEqual(vpn.normalize_exception('=https://example.org/path'), '=example.org')
        for invalid in (None, 42, 'https://[::bad', 'fe80::1%eth0', 'a' * 64 + '.test'):
            with self.subTest(invalid=invalid), self.assertRaises(vpn.VpnError):
                vpn.normalize_exception(invalid)

    def test_exception_actions_validate_normalize_persist_and_reconnect(self):
        value = dict(self.model, profiles=[], groups=[], selectedProfile=-1, exceptions=['old.test'])
        vpn.atomic_json(self.root / 'profiles.json', value)
        with patch.object(vpn, 'connection_status', return_value={'connected': True}), \
             patch.object(vpn, 'connect') as reconnect:
            with self.assertRaisesRegex(vpn.VpnError, 'Invalid direct-routing exception'):
                vpn.dispatch('exceptions-add', {'entries': ['bad!domain']})
            self.assertEqual(vpn.read_json(self.root / 'profiles.json')['exceptions'], ['old.test'])

            state = vpn.dispatch('exceptions-add', {'entries': [' Example.COM ', '*.example.org',
                                                                'https://Site.Test/path', '=Exact.Test',
                                                                '10.0.0.7', 'example.com']})
            expected = ['old.test', 'example.com', 'example.org', 'site.test', '=exact.test', '10.0.0.7/32']
            self.assertEqual(state['exceptions'], expected)
            self.assertEqual(reconnect.call_args.args[0]['exceptions'], expected)

            state = vpn.dispatch('exceptions-remove', {'entries': ['example.com', '10.0.0.7']})
            expected = ['old.test', 'example.org', 'site.test', '=exact.test']
            self.assertEqual(state['exceptions'], expected)
            self.assertEqual(vpn.read_json(self.root / 'profiles.json')['exceptions'], expected)
            self.assertEqual(reconnect.call_count, 2)


if __name__ == '__main__':
    unittest.main()
