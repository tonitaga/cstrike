(function () {
    "use strict";
    var route = location.hash;
    if (route.indexOf("#!contents;") !== 0 && route.indexOf("#!inventory;") !== 0
        && route.indexOf("#!stats;") !== 0 && route.indexOf("#!history;") !== 0
        && route.indexOf("#!topinv;") !== 0) return;

    var alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUV";
    var tiers = [
        ["common", "Обычные скины", "common", "Обычные"],
        ["rare", "Редкие скины", "rare", "Редкие"],
        ["epic", "Эпические скины", "epic", "Эпические"],
        ["legendary", "Легендарное оружие", "legendary", "Легендарное оружие"],
        ["knives", "Легендарные ножи", "legendary", "Ножи"]
    ];
    var page = document.getElementById("case-contents");
    var heading = document.getElementById("contents-title");
    var sections = document.getElementById("contents-groups");
    var nav = document.getElementById("contents-nav");

    document.getElementById("reveal-scene").className += " hidden";
    document.body.className += " contents-mode";
    page.className = "case-contents";

    function element(tag, className, value) {
        var node = document.createElement(tag);
        node.className = className;
        if (value) node.textContent = value;
        return node;
    }

    function archivedCard(id) {
        var weapons = ["M4A1", "AK-47", "Glock", "Deagle", "AWP", "USP"];
        var rarities = ["Обычный", "Редкий", "Эпический", "Легендарный"];
        var tiersByExtra = [0, 0, 0, 1, 1, 1, 2, 2, 3];
        var knifeNames = ["Бабочка", "Skeleton", "Karambit", "Bayonet"];
        var weapon = "Архив", rarity = 3, knife = false;
        if (id >= 0 && id < 24) {
            weapon = weapons[Math.floor(id / 4)];
            rarity = id % 4;
        } else if (id >= 24 && id < 28) {
            weapon = "Бабочка";
            knife = true;
            rarity = id - 24;
        } else if (id >= 28 && id < 82) {
            var extra = id - 28;
            weapon = weapons[Math.floor(extra / 9)];
            rarity = tiersByExtra[extra % 9];
        } else if (id >= 82 && id < 110) {
            var variant = id - 78;
            knife = true;
            weapon = knifeNames[Math.min(3, Math.floor(variant / 8))];
            rarity = variant < 8 ? variant % 4 : Math.floor(((variant - 8) % 8) / 2);
        } else if (id >= 110 && id < 123) {
            var paletteSlot = id - 110;
            knife = paletteSlot >= 11;
            weapon = knife ? (paletteSlot === 11 ? "Бабочка" : "Karambit") : "AWP";
            rarity = knife ? 3 : Math.min(3, Math.floor(paletteSlot / 3));
        }
        return {weapon: weapon, name: "Архивный скин #" + id, rarity: rarities[rarity],
            tier: ["common", "rare", "epic", "legendary"][rarity], knife: knife};
    }

    function formatPercent(value) {
        return value.toFixed(4).replace(/\.?0+$/, "").replace(".", ",") + "%";
    }

    function fail() {
        heading.textContent = "Содержимое недоступно";
        sections.appendChild(element("p", "contents-error", "Закрой окно и снова выбери «Просмотр содержимого»."));
    }

    function showPage(title) {
        document.getElementById("reveal-scene").className += " hidden";
        document.body.className += " contents-mode";
        page.className = "case-contents";
        document.getElementById("contents-kicker").className = "hidden";
        heading.textContent = title;
        document.title = title;
    }

    function decodeRankName(encoded) {
        var symbols = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
        var escaped = "", bytes = [], bits = 0, value = 0;
        for (var i = 0; i < encoded.length; i++) {
            value = (value << 6) | symbols.indexOf(encoded.charAt(i));
            bits += 6;
            if (bits >= 8) {
                bits -= 8;
                var byte = (value >>> bits) & 255;
                bytes.push(byte);
                escaped += "%" + ("0" + byte.toString(16)).slice(-2);
            }
        }
        try {
            return decodeURIComponent(escaped);
        } catch (error) {
            return bytes.map(function (byte) {
                if (byte >= 192) return String.fromCharCode(byte + 848);
                if (byte === 168) return "Ё";
                if (byte === 184) return "ё";
                return String.fromCharCode(byte);
            }).join("");
        }
    }

    function rankNumber(value) {
        return value.replace(".", ",").replace(/\B(?=(\d{3})+(?:,|$))/g, "\u00a0");
    }

    function rankSkin(id) {
        var cell = element("td", "rank-skin");
        if (id < 0) {
            cell.textContent = "—";
            return cell;
        }
        var card = caseCards[id] || archivedCard(id);
        var label = card.weapon + " · " + card.name;
        var frame = element("div", "rank-skin-frame " + (card.knife ? "history-knife" : card.tier));
        var img = element("img", "rank-skin-image");
        img.alt = "";
        img.onerror = function () { this.style.display = "none"; };
        img.src = card.image || "skins/" + id + ".png";
        frame.appendChild(img);
        frame.title = label + " — " + (card.knife ? "Легендарный нож" : card.rarity);
        frame.appendChild(element("span", "rank-skin-name", label));
        cell.appendChild(frame);
        return cell;
    }

    if (route.indexOf("#!topinv;") === 0) {
        showPage("Топ инвентарей");
        page.className += " inventory-ranking";
        nav.style.display = "none";
        var records = route.slice("#!topinv;".length).split(";");
        var personal = /^(\d+),(\d+),(\d+\.\d{2})$/.exec(records.shift());
        var rowPattern = /^(\d+),([0-9a-f]+),(\d+\.\d{2}),([0-9a-f]+),([0-9a-f]+),(-?\d+),([\w-]*)$/i;
        if (records.pop() !== "" || !personal || records.length > 15 || typeof caseCards === "undefined"
            || !records.every(function (record) { return rowPattern.test(record); })) {
            sections.appendChild(element("p", "contents-error", "Снова открой топ инвентарей из меню статистики."));
            return;
        }

        var summary = element("div", "rank-summary");
        var position = element("div", "rank-summary-item");
        var personalRank = Number(personal[1]);
        position.appendChild(element("span", "rank-label", "Ваше место"));
        position.appendChild(element("strong", "rank-summary-value", personalRank ? "№ " + rankNumber(personal[1]) : "Вне рейтинга"));
        if (personalRank) position.appendChild(element("span", "rank-caption", " из " + rankNumber(personal[2])));
        var capital = element("div", "rank-summary-item");
        capital.appendChild(element("span", "rank-label", "Ваш инвентарь"));
        capital.appendChild(element("strong", "rank-summary-value", rankNumber(personal[3])));
        capital.appendChild(element("span", "rank-caption", " жет."));
        summary.appendChild(position);
        summary.appendChild(capital);
        sections.appendChild(summary);
        if (!records.length) {
            sections.appendChild(element("p", "contents-error", "В рейтинге пока нет игроков со скинами."));
            return;
        }

        var tableWrap = element("div", "rank-table-wrap");
        var table = element("table", "rank-table");
        var head = element("thead", ""), headRow = element("tr", "");
        var columns = ["#", "Игрок", "Кейсы", "Капитал, жет.", "Легендарки", "Ножи", "Самый дорогой скин"];
        var classes = ["rank-place", "rank-player", "rank-cases", "rank-capital", "rank-legendary", "rank-knives", "rank-skin"];
        for (var ci = 0; ci < columns.length; ci++) {
            var th = element("th", classes[ci], columns[ci]);
            th.scope = "col";
            headRow.appendChild(th);
        }
        head.appendChild(headRow);
        table.appendChild(head);

        var body = element("tbody", "");
        for (var ri = 0; ri < records.length; ri++) {
            var entry = rowPattern.exec(records[ri]);
            var place = Number(entry[1]);
            var medal = place >= 1 && place <= 3 ? " rank-medal rank-" + place : "";
            var tr = element("tr", (ri % 2 ? "rank-alt" : "") + medal);
            var placeCell = element("td", "rank-place");
            placeCell.appendChild(element("span", "rank-number", entry[1]));
            tr.appendChild(placeCell);
            var name = decodeRankName(entry[7]) || "Игрок";
            var player = element("th", "rank-player", name);
            player.scope = "row";
            player.title = name;
            tr.appendChild(player);
            tr.appendChild(element("td", "rank-cases", rankNumber(String(parseInt(entry[2], 16)))));
            tr.appendChild(element("td", "rank-capital", rankNumber(entry[3])));
            tr.appendChild(element("td", "rank-legendary", rankNumber(String(parseInt(entry[4], 16)))));
            tr.appendChild(element("td", "rank-knives", rankNumber(String(parseInt(entry[5], 16)))));
            tr.appendChild(rankSkin(Number(entry[6])));
            body.appendChild(tr);
        }
        table.appendChild(body);
        tableWrap.appendChild(table);
        sections.appendChild(tableWrap);
        return;
    }

    if (route.indexOf("#!history;") === 0) {
        showPage("История выпадений");
        nav.style.display = "none";
        var records = route.slice("#!history;".length);
        if (!records) {
            sections.appendChild(element("p", "contents-error", "В истории пока нет выпадений."));
            return;
        }
        if (!/^(?:\d+,\d+,\d+,[01];){1,7}$/.test(records) || typeof caseCards === "undefined") {
            sections.appendChild(element("p", "contents-error", "Снова открой историю из меню статистики."));
            return;
        }
        sections.className = "stats-table-wrap history-wrap";
        var historyTable = element("table", "stats-table history-table");
        var historyHead = document.createElement("thead"), historyBody = document.createElement("tbody");
        var header = document.createElement("tr"), headers = ["Кейс", "Скин", "Результат"];
        for (var h = 0; h < headers.length; h++) {
            var column = element("th", "", headers[h]);
            column.scope = "col";
            header.appendChild(column);
        }
        historyHead.appendChild(header);
        historyTable.appendChild(historyHead);

        var rows = records.split(";");
        document.getElementById("contents-count").textContent = "Выпадений на странице: " + (rows.length - 1);
        for (var ri = 0; ri < rows.length - 1; ri++) {
            var row = rows[ri].split(",");
            var skinId = Number(row[1]);
            var card = caseCards[skinId] || archivedCard(skinId);
            var rarityClass = card.knife ? "history-knife" : card.tier;
            var trHistory = element("tr", ri % 2 ? "stats-row-alt" : "");
            trHistory.appendChild(element("th", "history-number", "#" + row[0]));
            var skin = element("td", "history-skin");
            var img = element("img", "history-image " + rarityClass);
            img.src = card.image || "skins/" + skinId + ".png";
            img.alt = card.name;
            img.onerror = function () { this.style.display = "none"; };
            skin.appendChild(img);
            skin.appendChild(element("span", "history-name", card.weapon + " · " + card.name));
            skin.appendChild(element("span", "history-rarity " + rarityClass, card.rarity + (card.knife ? " нож" : "")));
            trHistory.appendChild(skin);
            var sold = Number(row[2]) > 0;
            var resultCell = element("td", "history-result");
            resultCell.appendChild(element("span", sold ? "history-status history-sold" : "history-status", sold ? "Автопродажа" : "В инвентаре"));
            if (sold) resultCell.appendChild(element("strong", "history-credit", "+" + rankNumber(row[2]) + (row[3] === "1" ? " жет." : " снеж.")));
            trHistory.appendChild(resultCell);
            historyBody.appendChild(trHistory);
        }
        historyTable.appendChild(historyBody);
        sections.appendChild(historyTable);
        return;
    }

    var statsRequest = /^#!stats;(\d+);(\d+);(\d+);(\d+);(\d+)$/.exec(route);
    if (route.indexOf("#!stats;") === 0) {
        showPage("Ваша статистика");
        nav.style.display = "none";
        document.getElementById("contents-count").textContent = "За всё время";
        sections.className = "case-stat-grid";
        if (!statsRequest) {
            fail();
            return;
        }
        var labels = ["Открыто кейсов", "Получено снежинок", "Получено жетонов", "Выпало легендарных предметов", "Выпало ножей"];
        for (var si = 0; si < labels.length; si++) {
            var stat = element("div", "case-stat" + (si === 0 ? " case-stat-total" : ""));
            stat.appendChild(element("span", "case-stat-label", labels[si]));
            stat.appendChild(element("strong", "case-stat-value", rankNumber(statsRequest[si + 1])));
            sections.appendChild(stat);
        }
        return;
    }

    var inventoryRequest = /^#!inventory;([0-9a-zA-V]*)(?:;([0-9a-zA-V,]*))?$/.exec(route);
    if (route.indexOf("#!inventory;") === 0) {
        showPage("Инвентарь скинов");
        if (typeof caseCards === "undefined" || !inventoryRequest || inventoryRequest[1].length % 2) {
            fail();
            return;
        }
        nav.style.display = "none";
        var inventoryGroups = {common: [], rare: [], epic: [], legendary: [], knives: []};
        var codes = inventoryRequest[1], ownedIds = {}, quantities = {}, inventoryCount = 0;
        var entries = (inventoryRequest[2] || "").split(",");
        for (var entry = 0; entry < entries.length; entry++) {
            var fields = /^([0-9a-zA-V])([0-9a-zA-V])(\d+)$/.exec(entries[entry]);
            if (fields) {
                quantities[alphabet.indexOf(fields[1]) * alphabet.length + alphabet.indexOf(fields[2])] = Number(fields[3]);
            }
        }
        for (var ii = 0; ii < codes.length; ii += 2) {
            var itemId = alphabet.indexOf(codes.charAt(ii)) * alphabet.length + alphabet.indexOf(codes.charAt(ii + 1));
            var ownedItem = caseCards[itemId] || archivedCard(itemId);
            if (itemId < 0 || ownedIds[itemId]) continue;
            ownedIds[itemId] = true;
            var copies = quantities[itemId] || 1;
            inventoryCount += copies;
            inventoryGroups[ownedItem.knife ? "knives" : ownedItem.tier].push({item: ownedItem, copies: copies});
        }
        var ending = inventoryCount % 100 >= 11 && inventoryCount % 100 <= 14 ? "предметов"
            : inventoryCount % 10 === 1 ? "предмет"
            : inventoryCount % 10 >= 2 && inventoryCount % 10 <= 4 ? "предмета" : "предметов";
        document.getElementById("contents-count").textContent = inventoryCount + " " + ending;
        var inventoryOrder = [["common", "Обычные"], ["rare", "Редкие"], ["epic", "Эпические"], ["legendary", "Легендарные"], ["knives", "Ножи"]];
        for (var ig = 0; ig < inventoryOrder.length; ig++) {
            var invMeta = inventoryOrder[ig], invItems = inventoryGroups[invMeta[0]];
            if (!invItems.length) continue;
            var invSection = element("section", "loot-group");
            invSection.appendChild(element("h2", "loot-group-title " + (invMeta[0] === "knives" ? "legendary" : invMeta[0]), invMeta[1]));
            var invRow = element("div", "loot-row inventory-grid");
            invRow.tabIndex = 0;
            invRow.setAttribute("role", "region");
            invRow.setAttribute("aria-label", invMeta[1]);
            for (var ic = 0; ic < invItems.length; ic++) {
                var invItem = invItems[ic].item, invCopies = invItems[ic].copies;
                var invCard = element("article", "loot-card");
                var invImg;
                if (invItem.image) {
                    invImg = element("img", "loot-image");
                    invImg.width = 146;
                    invImg.height = 68;
                    invImg.alt = invItem.weapon + " · " + invItem.name;
                    invImg.src = invItem.image;
                } else {
                    invImg = element("div", "loot-image inventory-placeholder", "Архивное превью недоступно");
                }
                invCard.appendChild(invImg);
                var invDetail = element("div", "loot-detail " + invItem.tier);
                invDetail.appendChild(element("span", "loot-weapon", invItem.weapon));
                invDetail.appendChild(element("strong", "loot-name", invItem.name));
                invDetail.appendChild(element("span", "inventory-rarity", invItem.rarity + (invCopies > 1 ? " · ×" + invCopies : "")));
                invCard.appendChild(invDetail);
                invRow.appendChild(invCard);
            }
            invSection.appendChild(invRow);
            sections.appendChild(invSection);
        }
        if (!inventoryCount)
            sections.appendChild(element("p", "contents-error", "Пока нет полученных скинов."));
        return;
    }

    var request = /^#!contents;(\d+);([^;]+)(?:;([0-9a-v]{12}))?$/.exec(route);
    if (!request || typeof caseSkinIds === "undefined" || typeof caseCards === "undefined") {
        fail();
        return;
    }
    var caseId = Number(request[1]), allowed = caseSkinIds[caseId];
    if (!allowed) {
        fail();
        return;
    }
    var ownership = request[3], ownedCount = 0;
    var rows = request[2].split(","), seen = {}, total = 0, count = 0, groups = {};
    for (var i = 0; i < rows.length; i++) {
        var bucket = /^(\d{1,5}):([0-9a-zA-V]+)$/.exec(rows[i]);
        if (!bucket || Number(bucket[1]) <= 0) {
            fail();
            return;
        }
        var weight = Number(bucket[1]), codes = bucket[2];
        total += weight;
        for (var j = 0; j < codes.length; j++) {
            var slot = alphabet.indexOf(codes.charAt(j));
            var cardId = allowed[slot], item = caseCards[cardId];
            if (!item) {
                fail();
                return;
            }
            var tier = item.knife ? "knives" : item.tier;
            if (!groups[tier]) groups[tier] = {items: [], chance: 0};
            var odds = weight / codes.length / 100;
            groups[tier].chance += odds;
            var row = seen[cardId];
            var owned = !!ownership && (alphabet.indexOf(ownership.charAt(Math.floor(slot / 5))) & (1 << slot % 5)) !== 0;
            if (row) {
                row.odds += odds;
                row.owned = row.owned || owned;
            } else {
                row = {item: item, odds: odds, owned: owned};
                seen[cardId] = row;
                groups[tier].items.push(row);
                count++;
            }
        }
    }
    if (total !== 10000) {
        fail();
        return;
    }
    var name = typeof caseNames === "undefined" ? "" : caseNames[caseId];
    heading.textContent = name || "Кейс";
    document.title = "Содержимое · " + heading.textContent;
    var ending = count % 100 >= 11 && count % 100 <= 14 ? "скинов"
        : count % 10 === 1 ? "скин" : count % 10 >= 2 && count % 10 <= 4 ? "скина" : "скинов";
    if (ownership) {
        for (var id in seen) {
            if (seen.hasOwnProperty(id) && seen[id].owned) ownedCount++;
        }
    }
    document.getElementById("contents-count").textContent = ownership
        ? "Собрано " + ownedCount + " из " + count : count + " " + ending;

    var filters = [];
    if (ownership) {
        var toggle = element("button", "case-unowned-toggle", "Не собрано");
        var complete = element("p", "contents-error hidden", "Все скины из этого кейса уже в коллекции.");
        toggle.type = "button";
        toggle.setAttribute("aria-pressed", "false");
        toggle.onclick = function () {
            var missingOnly = toggle.getAttribute("aria-pressed") !== "true";
            toggle.setAttribute("aria-pressed", missingOnly ? "true" : "false");
            sections.className = missingOnly ? "case-missing-only" : "";
            complete.className = missingOnly && ownedCount === count ? "contents-error" : "contents-error hidden";
            for (var f = 0; f < filters.length; f++) {
                var hidden = missingOnly && !filters[f].hasMissing;
                filters[f].section.style.display = hidden ? "none" : "";
                filters[f].jump.style.display = hidden ? "none" : "";
            }
        };
        nav.appendChild(toggle);
        sections.appendChild(complete);
    }

    function addSection(meta, group) {
        var section = element("section", "loot-group");
        var title = element("h2", "loot-group-title " + meta[2], meta[1]);
        var chance = formatPercent(group.chance);
        title.appendChild(element("small", "", "Шанс категории " + chance));
        section.appendChild(title);
        var strip = element("div", "loot-row");
        strip.tabIndex = 0;
        strip.setAttribute("role", "region");
        strip.setAttribute("aria-label", meta[1]);
        section.appendChild(strip);
        sections.appendChild(section);
        var jump = element("button", "", meta[3]);
        jump.type = "button";
        jump.appendChild(element("strong", "", chance));
        jump.onclick = function () { section.scrollIntoView(); };
        nav.appendChild(jump);
        var hasMissing = false;
        for (var i = 0; i < group.items.length; i++) {
            var row = group.items[i], item = row.item;
            var card = element("article", "loot-card" + (row.owned ? " case-owned" : ""));
            if (!row.owned) hasMissing = true;
            var img = element("img", "loot-image");
            img.width = 146;
            img.height = 68;
            img.alt = item.weapon + " · " + item.name;
            img.src = item.image;
            card.appendChild(img);
            var detail = element("div", "loot-detail " + item.tier);
            detail.appendChild(element("span", "loot-weapon", item.weapon));
            detail.appendChild(element("strong", "loot-name", item.name));
            if (row.owned) detail.appendChild(element("span", "case-owned-label", "✓ Уже есть"));
            var metaRow = element("div", "loot-meta");
            metaRow.appendChild(element("span", "", item.rarity));
            var odds = element("span", "loot-odds", formatPercent(row.odds));
            odds.title = "Шанс на этот скин";
            metaRow.appendChild(odds);
            detail.appendChild(metaRow);
            card.appendChild(detail);
            strip.appendChild(card);
        }
        filters.push({section: section, jump: jump, hasMissing: hasMissing});
    }

    for (var tier = 0; tier < tiers.length; tier++) {
        var group = groups[tiers[tier][0]];
        if (group) addSection(tiers[tier], group);
    }
}());
