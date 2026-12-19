-- Merchant's Favor's fakes (squire/tests/test_favor.py), loaded after fakegame.lua: a merchant row's cost in a currency
-- (fake.merchant[i] = {id, name, price = 0, currency = true, cost = n, currencyName}) and the bags opened for a fill.
function GetMerchantItemCostItem(i, j)
    local m = fake.merchant[i]
    if m and m.currency and j == 1 then return 134400, m.cost or 0, nil, m.currencyName or "Merchant's Favor" end
end
fake.bagsOpened = 0
function OpenAllBags() fake.bagsOpened = fake.bagsOpened + 1 end
