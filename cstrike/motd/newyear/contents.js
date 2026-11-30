(function () {
    "use strict";
    if (location.hash.indexOf("#!contents;") !== 0) return;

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

    function formatPercent(value) {
        return value.toFixed(4).replace(/\.?0+$/, "").replace(".", ",") + "%";
    }

    function fail() {
        heading.textContent = "Содержимое недоступно";
        sections.appendChild(element("p", "contents-error", "Закрой окно и снова выбери «Просмотр содержимого»."));
    }

    var request = /^#!contents;(\d+);(.+)$/.exec(location.hash);
    if (!request || typeof caseSkinIds === "undefined" || typeof caseCards === "undefined") {
        fail();
        return;
    }
    var caseId = Number(request[1]), allowed = caseSkinIds[caseId];
    if (!allowed) {
        fail();
        return;
    }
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
            var cardId = allowed[alphabet.indexOf(codes.charAt(j))], item = caseCards[cardId];
            if (!item) {
                fail();
                return;
            }
            var tier = item.knife ? "knives" : item.tier;
            if (!groups[tier]) groups[tier] = {items: [], chance: 0};
            var odds = weight / codes.length / 100;
            groups[tier].chance += odds;
            var row = seen[cardId];
            if (row) {
                row.odds += odds;
            } else {
                row = {item: item, odds: odds};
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
    document.getElementById("contents-count").textContent = count + " " + ending;

    function addSection(meta, group) {
        var section = element("section", "loot-group");
        var title = element("h2", "loot-group-title " + meta[2], meta[1]);
        var chance = formatPercent(group.chance);
        title.appendChild(element("small", "", "Всего " + chance));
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
        for (var i = 0; i < group.items.length; i++) {
            var row = group.items[i], item = row.item;
            var card = element("article", "loot-card");
            var img = element("img", "loot-image");
            img.width = 146;
            img.height = 68;
            img.alt = item.weapon + " · " + item.name;
            img.src = item.image;
            card.appendChild(img);
            var detail = element("div", "loot-detail " + item.tier);
            detail.appendChild(element("span", "loot-weapon", item.weapon));
            detail.appendChild(element("strong", "loot-name", item.name));
            var metaRow = element("div", "loot-meta");
            metaRow.appendChild(element("span", "", item.rarity));
            var odds = element("span", "loot-odds", formatPercent(row.odds));
            odds.title = "Шанс на этот скин";
            metaRow.appendChild(odds);
            detail.appendChild(metaRow);
            card.appendChild(detail);
            strip.appendChild(card);
        }
    }

    for (var tier = 0; tier < tiers.length; tier++) {
        var group = groups[tiers[tier][0]];
        if (group) addSection(tiers[tier], group);
    }
}());
