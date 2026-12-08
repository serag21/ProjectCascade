-- Hype release (H2): the SHOP panel. Presentation and purchase prompts only;
-- the server verifies ownership and grants every product (Main MARKETPLACE).
-- Every row says exactly what you get. Prices are read live from the platform
-- (regional pricing) and fall back to the catalog list price while loading.
local ShopView = {}

-- Pure: the label for a product's reward line, from the server's exact offers.
function ShopView.offerText(item, offers, money)
	offers = type(offers) == "table" and offers or {}
	if item.key == "skip_zone" then
		local name = offers.skip_zone
		return if type(name) == "string" then "Unlock " .. name .. " now" else "Every zone is open: pays cash instead"
	end
	local cash = offers[item.key]
	return if type(cash) == "number" then "+" .. money(cash) .. " cash right now" else "+" .. item.minutes .. " min of income"
end

-- ctx: {Shop, marketplace (MarketplaceService), player, money, reducedMotion}
function ShopView.builder(ctx)
	local Shop = ctx.Shop
	local prices = {} -- ["pass:id"|"product:id"] = Robux or false while loading
	local function priceOf(kind, id, fallback)
		local cacheKey = kind .. ":" .. id
		local cached = prices[cacheKey]
		if type(cached) == "number" then return cached end
		if cached == nil then
			prices[cacheKey] = false
			task.spawn(function()
				local ok, info = pcall(function()
					return ctx.marketplace:GetProductInfoAsync(id, if kind == "pass" then Enum.InfoType.GamePass else Enum.InfoType.Product)
				end)
				if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then prices[cacheKey] = info.PriceInRobux end
			end)
		end
		return fallback
	end

	return function(body, s, ui)
		local t = s and s.tycoon or {}
		local owned = type(t.passes) == "table" and t.passes or {}
		local order = 0
		local function header(textValue)
			order += 1
			local r = ui.row(body, order, 34)
			r.BackgroundTransparency = 1
			ui.rowText(r, textValue, {Size = UDim2.new(1, -24, 1, -4), Font = Enum.Font.BuilderSansExtraBold})
		end
		header("GAME PASSES • yours forever")
		for _, item in ipairs(Shop.PASSES) do
			local id = Shop.passId(item.key)
			if not id then continue end
			order += 1
			local r = ui.row(body, order, 84)
			ui.rowText(r, item.icon .. " " .. item.name .. "\n" .. table.concat(item.lines, " • "), {TextScaled = true})
			if owned[item.key] then
				ui.rowButton(r, "OWNED ✓", Color3.fromRGB(200, 230, 200))
			else
				ui.rowButton(r, "R$ " .. priceOf("pass", id, item.price), Color3.fromRGB(255, 219, 90), function()
					pcall(function() ctx.marketplace:PromptGamePassPurchase(ctx.player, id) end)
				end)
			end
		end
		header("BOOSTS • exact amounts, no luck involved")
		for _, item in ipairs(Shop.PRODUCTS) do
			local id = Shop.productId(item.key)
			if not id then continue end
			order += 1
			local r = ui.row(body, order, 70)
			ui.rowText(r, item.name .. "\n" .. ShopView.offerText(item, t.offers, ctx.money), {TextScaled = true})
			ui.rowButton(r, "R$ " .. priceOf("product", id, item.price), Color3.fromRGB(120, 255, 140), function()
				pcall(function() ctx.marketplace:PromptProductPurchase(ctx.player, id) end)
			end)
		end
		order += 1
		local note = ui.row(body, order, 44)
		note.BackgroundTransparency = 1
		ui.rowText(note, "Purchases are optional: every Spark, zone and rebirth can be reached by playing.", {Size = UDim2.new(1, -24, 1, -8), TextScaled = true})
	end
end

return ShopView
