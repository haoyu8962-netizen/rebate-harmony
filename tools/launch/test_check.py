import unittest
from check import check, LINK_HOST


class LaunchTest(unittest.TestCase):
    def setUp(self):
        self.custom = {'scheme': 'couli', 'host': 'r'}
        self.web = {'scheme': 'https', 'host': LINK_HOST, 'pathStartWith': '/i/'}
        self.skill = {'actions': ['ohos.want.action.viewData'], 'entities': ['entity.system.browsable'],
                      'domainVerify': True, 'uris': [self.web, dict(self.web, pathStartWith='/r/')]}
        self.entry = {'name': 'EntryAbility', 'exported': True,
                      'skills': [{'actions': ['ohos.want.action.viewData'], 'uris': [self.custom]}, self.skill]}
        self.module = {'module': {'abilities': [self.entry]}}
        self.registry = [
            {'kind': 'custom_scheme', 'scheme': 'couli', 'source_sdk': None, 'platforms': ['harmony']},
            {'kind': 'verified_link', 'verified': True, 'host': LINK_HOST, 'path_prefix': '/i/',
             'source_sdk': None, 'platforms': ['harmony']}]
        self.registry.append(dict(self.registry[1], path_prefix='/r/'))
        self.variant = "static deepLinkConfig(): DeepLinkConfig {return new DeepLinkConfig(['couli'], ['l.couliapp.com']);}"

    def problems(self, debug=False):
        return check(self.module, self.registry, self.variant, debug)

    def test_matching(self):
        self.assertFalse(self.problems())
        self.assertTrue(self.problems(True))

    def test_only_debug(self):
        self.custom['scheme'] = 'couli-debug'
        self.entry['skills'].pop()
        self.assertFalse(self.problems(True))
        self.assertTrue(self.problems())

    def test_no_callback_or_other_platform_as_verified_domain(self):
        for key, value in [('platforms', ['ios']), ('source_sdk', 'wx'), ('verified', False),
                           ('host', 'alt.example.test'), ('path_prefix', '/r/')]:
            with self.subTest(key=key):
                prior = self.registry[1][key]
                self.registry[1][key] = value
                self.assertTrue(self.problems())
                self.registry[1][key] = prior

    def test_https_must_verify(self):
        for name in ('actions', 'entities', 'domainVerify'):
            prior = self.skill.pop(name)
            self.assertTrue(self.problems())
            self.skill[name] = prior

    def test_actual_paths(self):
        self.web['pathStartWith'] = '/r/'
        self.assertTrue(self.problems())
        self.web['pathStartWith'] = ''
        self.assertTrue(self.problems())

    def test_reject_whole_domain_and_overbroad_handlers(self):
        for uri in [{'scheme': 'http', 'host': LINK_HOST}, {'scheme': 'couli'},
                    {'scheme': 'https', 'host': '*', 'pathStartWith': '/i/'}]:
            self.skill['uris'].append(uri)
            self.assertTrue(self.problems())
            self.skill['uris'].pop()
        self.web['pathStartWith'] = '/'
        self.registry[1]['path_prefix'] = '/'
        self.assertTrue(self.problems())

    def test_ability_and_runtime(self):
        self.entry['exported'] = False
        self.assertTrue(self.problems())
        self.entry['exported'] = True
        self.variant = '/*' + self.variant + '*/ static deepLinkConfig() { return DeepLinkConfig.EMPTY; }'
        self.assertTrue(self.problems())


if __name__ == '__main__':
    unittest.main()
