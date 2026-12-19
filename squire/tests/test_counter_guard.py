"""UI-41 (11-16: "i hit the button anyway and it vendored it instead"): a bag item used while a vendor, the bank, the
mailbox or the auction house is open is sold, banked, attached or listed: such a row waits and no button is armed with it."""
import unittest

from harness import SquireCase

ASKER = '''
local _, FS = ...
local M = FS.module('Counter test', {})
M:listen('Core.ready', function()
    M:need('open', {words = 'Open Small Sack', urgency = 'now', quick = true, act = {type = 'item', item = '0 1'}})
    M:need('eat', {words = 'Eat Roasted Boar', urgency = 'now', act = {type = 'item', item = '0 2'}})
    M:need('cast', {words = 'Cast Teleport', urgency = 'now', act = {type = 'spell', spell = 'Teleport: Stormwind'}})
end)
'''


class CounterGuardTests(SquireCase):
    def setUp(self):
        self.s = self.make(ui=True)
        self.s.module(ASKER, name='counter test')
        self.s.login()
        self.s.advance(2)
        self.s.frame(3)

    def debug(self):
        return self.s.pyev("NS.ask('Director', 'debug')")

    def row(self, key):
        for r in self.s.pyev("(NS.ask('Director', 'list'))") or []:
            if r['id'] == 'Counter test:' + key:
                return r
        return None

    def test_a_bag_item_waits_while_a_vendor_is_open(self):
        self.assertEqual(self.debug()['quick'], 'Counter test:open')
        self.assertIsNone(self.row('eat').get('wait'))
        self.s.fire('MERCHANT_SHOW')
        self.s.frame(3)
        self.assertIsNone(self.debug().get('quick'))                         # the sack is never sold by a press
        self.assertEqual(self.row('eat')['wait'], 'Close the vendor first (UI-41)')
        self.assertIsNone(self.row('cast').get('wait'))                      # a spell is safe at a vendor
        self.s.fire('MERCHANT_CLOSED')
        self.s.frame(3)
        self.assertEqual(self.debug()['quick'], 'Counter test:open')
        self.assertIsNone(self.row('eat').get('wait'))

    def test_the_bank_and_the_mailbox_too(self):
        self.s.fire('BANKFRAME_OPENED')
        self.s.frame(3)
        self.assertEqual(self.row('eat')['wait'], 'Close the bank first (UI-41)')
        self.s.fire('BANKFRAME_CLOSED')
        self.s.fire('MAIL_SHOW')
        self.s.frame(3)
        self.assertEqual(self.row('eat')['wait'], 'Close the mailbox first (UI-41)')


if __name__ == '__main__':
    unittest.main()
