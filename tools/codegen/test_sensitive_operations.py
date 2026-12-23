#!/usr/bin/env python3
"""BR-ID-10。对快照的内存副本做反例测试，确认签名、幂等和二次验证各自生效。"""
import unittest
from unittest.mock import patch

import gen


class SensitiveOperations(unittest.TestCase):
    def setUp(self):
        self.data = gen.load('contracts/openapi.json')
        self.withdrawal = self.data['paths']['/v1/withdrawals']['post']
        self.payout = self.data['paths']['/v1/me/payout-account']['put']

    def generate(self):
        with patch.object(gen, 'load', return_value=self.data):
            return gen.gen_api_operations()

    def test_current(self):
        self.generate()

    def test_missing_flag(self):
        self.withdrawal.pop('x-sensitive-operation')
        with self.assertRaises(gen.GenError):
            self.generate()

    def test_missing_second_factor_and_flag(self):
        self.payout.pop('x-sensitive-operation')
        self.payout.pop('x-step-up')
        with self.assertRaises(gen.GenError):
            self.generate()

    def test_wrong_second_factor(self):
        self.payout['x-step-up'] = 'phone_change'
        with self.assertRaises(gen.GenError):
            self.generate()

    def test_withdrawal_no_longer_sends_a_second_factor(self):
        self.withdrawal['x-step-up'] = 'withdraw'
        with self.assertRaises(gen.GenError):
            self.generate()

    def test_missing_abandon_action(self):
        self.data['components']['schemas']['IdempotencyAbandonAction']['enum'].remove('withdraw')
        with self.assertRaises(gen.GenError):
            self.generate()

    def test_requires_both_signature_and_idempotency(self):
        for key in ['x-signed', 'x-idempotent']:
            with self.subTest(key=key), patch.dict(self.withdrawal, {key: False}):
                with self.assertRaises(gen.GenError):
                    self.generate()

    def test_unmapped_change(self):
        self.payout['operationId'] = 'unknownPayout'
        with self.assertRaises(gen.GenError):
            self.generate()


if __name__ == '__main__':
    unittest.main()
