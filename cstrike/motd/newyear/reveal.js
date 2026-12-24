(function () {
    "use strict";
    if (location.hash.indexOf("#!contents;") === 0) return;
    if (location.hash.indexOf("#!history;") === 0) return;
    if (location.hash.indexOf("#!topinv;") === 0) return;
    if (location.hash.indexOf("#!upgrade;") === 0) return;
    var openingTime = 500, resultTime = 1500, specialResultTime = 3000, landingTime = 350;
    var heading = document.getElementsByTagName("h1")[0];
    var intro = document.getElementById("intro");
    var roulette = document.getElementById("roulette");
    var result = document.getElementById("result");
    var resultContent = document.getElementById("result-content");
    var saved = document.getElementById("saved");
    var alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUV";
    var mysteryKnife = "knife-mystery.png";
    var extended = location.hash.indexOf("#!.") === 0;
    var compact = /^#!~([^~]+)~([0-9a-v]+);(\d+,\d+,\d+,\d+,\d+);(\d+);(\d+)$/.exec(location.hash);
    var hash = compact ? "#!" + compact[1] : extended ? "#!" + location.hash.slice(3) : location.hash;
    var request = /^#([0-9a-zA-V,]+);(\d+);(\d+);(\d+);(\d+);([0-9,]+);(\d+)$/.exec(hash);
    var sequence = /^#!([0-9a-zA-V]+);([0-9a-zA-V]+);(\d+);(\d+);(\d+);(\d+);(\d+)(?:;([0-9a-zA-V]*);([0-9a-zA-V]*);(\d+);(\d+)(?:;(\d+))?)?$/.exec(hash);

    function show(element) {
        element.className = element.className.replace(/\s*hidden\b/, "");
    }

    function hide(element) {
        if (!/\bhidden\b/.test(element.className)) element.className += " hidden";
    }

    function text(tag, value) {
        var element = document.createElement(tag);
        element.appendChild(document.createTextNode(value));
        return element;
    }

    function rollingImage(item) {
        return item.knife ? mysteryKnife : item.image;
    }

    function imageUrl(path) {
        return path.indexOf("?") >= 0 ? path : path + "?v=13";
    }

    function showItem(block, item, reveal) {
        var picture = block.firstChild;
        var resultCard = block.className.indexOf("result-card") !== -1;
        var concealed = item.knife && !resultCard && !reveal;
        block.className = "card " + item.tier + (resultCard ? " result-card" : "")
            + (concealed ? " knife-mystery" : "");
        picture.src = imageUrl(concealed ? mysteryKnife : item.image);
        picture.alt = concealed ? "Нож" : item.weapon;
        picture.nextSibling.textContent = concealed ? "Нож" : item.weapon + " · " + item.name;
        block.lastChild.textContent = item.rarity;
    }

    function card(item, large) {
        var block = document.createElement("div");
        block.className = large ? "card result-card" : "card";
        block.appendChild(document.createElement("img"));
        block.appendChild(document.createElement("strong"));
        block.appendChild(document.createElement("span"));
        if (item) {
            showItem(block, item);
        }
        return block;
    }

    function showFallback() {
        hide(intro);
        show(saved);
        saved.firstElementChild.textContent = "Графическая рулетка недоступна";
        saved.lastElementChild.textContent = "Закрой окно и открой /skins. Результаты уже сохранены.";
    }

    var bulk = /^#!bulk;(\d+);(\d+);(\d+);(\d+);(\d+);([0-9a-zA-V]*)$/.exec(location.hash);
    if (bulk) {
        if (!showBulkSummary(bulk)) showFallback();
        return;
    }

    if ((!request && !sequence) || typeof caseCards === "undefined" || typeof caseSkinIds === "undefined") {
        showFallback();
        return;
    }

    var encoded = sequence ? [] : request[1].split(",");
    var startIndex = Number(sequence ? sequence[3] : request[2]);
    var targetIndex = Number(sequence ? sequence[4] : request[3]);
    var balance = Number(sequence ? sequence[5] : request[4]);
    var spinTime = Number(sequence ? sequence[6] : request[5]);
    var credits = sequence ? [] : request[6].split(",");
    var caseId = Number((sequence || request)[7]);
    var allowedCards = caseSkinIds[caseId];
    var tokens = typeof caseTokenGroups !== "undefined" && caseTokenGroups[caseId] === true;
    if (typeof caseNames !== "undefined" && caseNames[caseId]) {
        heading.textContent = caseNames[caseId].toUpperCase();
    }
    var headingText = heading.textContent;
    var rails = [];
    var winners = [];
    var sequenceItems = [];
    var fastGroups = [];
    var fast = sequence && sequence[12] === "1";
    var sequenceIndex = 0;
    var currentBalance = balance;
    var preload = {};
    var featuredBatchItem = null;
    if (sequence) {
        var packet = sequence[1], filler = sequence[2];
        var epicKnives = sequence[8] || "", legendaryKnives = sequence[9] || "";
        var epicWeight = Number(sequence[10] || 0), legendaryWeight = Number(sequence[11] || 0);
        var stride = compact ? 1 : extended ? 4 : 3;
        var count = packet.length / stride;
        var prices = compact ? compact[3].split(",") : [];
        var tiers = {common: 0, rare: 1, epic: 2, legendary: 3};
        if (!allowedCards || packet.length % stride || count > (compact ? 200 : 50)
            || targetIndex >= filler.length - 1 || (compact && (compact[2].length !== Math.ceil(count / 5)
            || Number(compact[4]) > count))) {
            showFallback();
            return;
        }
        for (var pos = 0; pos < packet.length; pos += stride) {
            var shift = (pos * 7) % filler.length;
            var strip = (filler.slice(shift) + filler.slice(0, shift)).split("");
            for (var cell = 0; cell < strip.length; cell++) {
                if (Math.abs(cell - targetIndex) <= 2) continue;
                var roll = Math.floor(Math.random() * 10000);
                var pool = roll < epicWeight ? epicKnives
                    : (roll < epicWeight + legendaryWeight ? legendaryKnives : "");
                if (pool.length) strip[cell] = pool.charAt(Math.floor(Math.random() * pool.length));
            }
            strip[targetIndex] = packet.charAt(pos);
            encoded.push(strip.join(""));
            var credit = 0;
            if (compact) {
                var mask = alphabet.indexOf(compact[2].charAt(Math.floor(pos / 5)));
                if (mask & (1 << (pos % 5))) {
                    var winner = caseCards[allowedCards[alphabet.indexOf(packet.charAt(pos))]];
                    if (!winner) { showFallback(); return; }
                    credit = pos + 1 === Number(compact[4]) ? Number(compact[5])
                        : Number(prices[winner.knife ? 4 : tiers[winner.tier]]);
                }
            } else {
                for (var digit = 1; digit < stride; digit++) {
                    credit = credit * alphabet.length + alphabet.indexOf(packet.charAt(pos + digit));
                }
            }
            credits.push(String(credit));
            currentBalance -= credit;
        }
        if (fast) {
            for (var start = 0; start < encoded.length; start += 5) {
                var group = [];
                for (var next = start; next < Math.min(start + 5, encoded.length); next++) group.push(next);
                fastGroups.push(group);
            }
        }
    }
    if (!allowedCards || !encoded.length || encoded.length > (compact ? 200 : sequence ? 50 : 5) || encoded.length !== credits.length || startIndex < 1
        || targetIndex <= startIndex || spinTime < 1000 || spinTime > 15000) {
        showFallback();
        return;
    }
    if (!sequence && encoded.length > 1) {
        result.className += " batch-result";
    }
    if (fast) {
        result.className += " batch-result";
    }
    for (var row = 0; row < encoded.length; row++) {
        if (encoded[row].length < 5 || encoded[row].length > 40
            || targetIndex >= encoded[row].length - 1 || !/^\d+$/.test(credits[row])) {
            showFallback();
            return;
        }
        var items = [];
        for (var i = 0; i < encoded[row].length; i++) {
            var item = caseCards[allowedCards[alphabet.indexOf(encoded[row].charAt(i))]];
            if (!item) { showFallback(); return; }
            items.push(item);
            var image = rollingImage(item);
            if (!preload[image]) {
                preload[image] = new Image();
                preload[image].src = imageUrl(image);
            }
        }
        winners.push(items[targetIndex]);
        if (sequence) sequenceItems.push(items);
        if (!sequence || row === 0 || (fast && row < fastGroups[0].length)) {
            var roller = document.createElement("div");
            var marker = document.createElement("div");
            var rail = document.createElement("div");
            roller.className = "roller";
            marker.className = "marker";
            rail.className = "rail";
            roller.appendChild(marker);
            roller.appendChild(rail);
            roulette.appendChild(roller);
            rails.push({roller: roller, rail: rail, items: items, first: -1});
        }
        if (!sequence) {
            var batchItem = items[targetIndex];
            if (needsSpecialResult(batchItem) && (!featuredBatchItem || batchItem.knife)) {
                featuredBatchItem = batchItem;
            }
            appendWinner(batchItem, Number(credits[row]));
        }
    }
    if (rails.length === 1 && !fast) roulette.className += " single-rail";

    function preloadImage(path) {
        if (!preload[path]) {
            preload[path] = new Image();
            preload[path].src = imageUrl(path);
        }
    }

    function appendWinner(item, credit) {
        var winner = card(item, true);
        if (credit > 0) {
            var note = text("div", "Дубликат: +" + credit + (tokens ? " жетонов" : " снежинок"));
            note.className = "sale";
            winner.appendChild(note);
        }
        resultContent.appendChild(winner);
    }

    function appendBalance(value) {
        var count = text("div", (tokens ? "Жетонов: " : "Снежинок: ") + value);
        count.className = "balance";
        resultContent.appendChild(count);
    }
    if (!sequence) appendBalance(balance);
    var requestFrame = window.requestAnimationFrame || window.msRequestAnimationFrame;
    var railStyle = document.createElement("div").style;
    var transformProperty = "transform" in railStyle ? "transform"
        : ("msTransform" in railStyle ? "msTransform" : null);

    function animate(duration, draw, done) {
        var started = Date.now();
        function frame() {
            var progress = Math.min(1, (Date.now() - started) / duration);
            draw(progress);
            if (progress < 1) {
                if (requestFrame) {
                    requestFrame.call(window, frame);
                } else {
                    window.setTimeout(frame, 16);
                }
            } else {
                done();
            }
        }
        frame();
    }

    var spinPosition = 0;
    var cardGap = 7;
    var resizePending = false;

    function queueResize() {
        if (resizePending) return;
        resizePending = true;
        window.setTimeout(function () {
            resizePending = false;
            sizeRails();
        }, 32);
    }

    function placeRails() {
        for (var i = 0; i < rails.length; i++) {
            var row = rails[i];
            var x = row.from + row.distance * spinPosition;
            // Keep one spare card on each side of the clipped viewport.
            var first = Math.max(0, Math.min(row.items.length - row.poolSize,
                Math.floor(-x / row.step) - 1));
            if (row.first !== first) {
                for (var j = 0; j < row.poolSize; j++) {
                    var index = first + j;
                    var tile = row.rail.children[index % row.poolSize];
                    if (tile.item !== row.items[index]) {
                        tile.item = row.items[index];
                        showItem(tile, tile.item);
                    }
                    tile.style.left = (j * row.step) + "px";
                }
                row.first = first;
            }
            // The strip stays a viewport wide even when far along the sequence.
            x += first * row.step;
            if (transformProperty) {
                row.rail.style[transformProperty] = "translateX(" + (spinPosition === 1 ? x : Math.round(x)) + "px)";
            } else {
                row.rail.style.left = x + "px";
            }
        }
    }

    function sizeRails() {
        if (!roulette.clientHeight) {
            return;
        }

        var count = rails.length;
        var height = roulette.clientHeight;
        var gap = Math.max(0, Math.min(14, Math.floor(height / (count * 12))));
        var usable = height - gap * (count - 1);
        var width = roulette.clientWidth;
        var widthLimit = count === 1
            ? Math.max(110, Math.min(340, Math.floor(width * 0.27)))
            : Math.max(150, Math.floor(width * (count === 2 ? 0.36 : 0.39)));
        for (var i = 0; i < count; i++) {
            var row = rails[i];
            var start = Math.floor(i * usable / count);
            var laneHeight = Math.floor((i + 1) * usable / count) - start;
            var font = Math.max(10, Math.min(19, Math.floor(laneHeight / 9)));
            var padding = laneHeight < 65 ? 2 : 6;
            var compact = count > 1 && laneHeight < 100;
            var pictureLimit = widthLimit - 2 * padding - (compact ? 104 : 2);
            var imageHeight = Math.max(1, Math.min(
                laneHeight - 2 * padding - (compact ? 5 : 3 * font + 8),
                Math.floor(pictureLimit * 224 / 480)));
            var imageWidth = Math.round(imageHeight * 480 / 224);
            var cardHeight = count === 1 || compact ? laneHeight
                : Math.min(laneHeight, imageHeight + 3 * font + 2 * padding + 8);
            var cardWidth = Math.min(widthLimit,
                Math.max(count === 1 ? 94 : 110, imageWidth + 2 * padding + (compact ? 104 : 2)));
            row.roller.className = compact ? "roller compact" : "roller";
            row.roller.style.top = (start + i * gap) + "px";
            row.roller.style.height = laneHeight + "px";
            row.rail.style.top = Math.floor((laneHeight - cardHeight) / 2) + "px";
            row.step = cardWidth + cardGap;
            row.from = (width - cardWidth) / 2 - startIndex * row.step;
            row.distance = (startIndex - targetIndex) * row.step;
            row.poolSize = Math.min(row.items.length, Math.ceil(width / row.step) + 3);
            row.first = -1;
            while (row.rail.children.length > row.poolSize) {
                row.rail.removeChild(row.rail.lastChild);
            }
            while (row.rail.children.length < row.poolSize) {
                row.rail.appendChild(card(null, false));
            }
            row.rail.style.width = (row.poolSize * row.step) + "px";
            for (var j = 0; j < row.poolSize; j++) {
                var tile = row.rail.children[j];
                var picture = tile.firstChild;
                tile.style.cssText = "width:" + cardWidth + "px;height:" + cardHeight
                    + "px;padding:" + padding + "px";
                picture.style.width = imageWidth + "px";
                picture.style.height = imageHeight + "px";
                picture.nextSibling.style.fontSize = font + "px";
                tile.lastChild.style.fontSize = Math.max(9, font - 2) + "px";
            }
        }
        placeRails();
        if (spinPosition === 1) {
            highlightWinner();
        }
    }

    function highlightWinner() {
        for (var i = 0; i < rails.length; i++) {
            var row = rails[i];
            var winner = row.rail.children[targetIndex % row.poolSize];
            showItem(winner, row.items[targetIndex], true);
            winner.className += " selected";
        }
    }

    function stop() {
        highlightWinner();
        var featured = featuredBatchItem;
        if (fast) {
            featured = null;
            while (resultContent.firstChild) resultContent.removeChild(resultContent.firstChild);
            var group = fastGroups[sequenceIndex];
            resultContent.appendChild(text("div", "Кейсы " + (group[0] + 1) + "-" + (group[group.length - 1] + 1)
                + " из " + sequenceItems.length));
            for (var gi = 0; gi < group.length; gi++) {
                var index = group[gi];
                var winner = sequenceItems[index][targetIndex];
                currentBalance += Number(credits[index]);
                appendWinner(winner, Number(credits[index]));
                if (needsSpecialResult(winner)) featured = winner;
            }
            appendBalance(currentBalance);
            result.className += " batch-special";
        } else if (sequence) {
            var credit = Number(credits[sequenceIndex]);
            var winner = sequenceItems[sequenceIndex][targetIndex];
            featured = needsSpecialResult(winner) ? winner : null;
            currentBalance += credit;
            while (resultContent.firstChild) resultContent.removeChild(resultContent.firstChild);
            resultContent.appendChild(text("div", "Кейс " + (sequenceIndex + 1) + " из " + sequenceItems.length));
            appendWinner(winner, credit);
            appendBalance(currentBalance);
        }
        var button = featured ? (fast ? showBatchSpecial(featured) : showSpecialResult(featured)) : null;
        window.setTimeout(function () {
            window.removeEventListener("resize", queueResize, false);
            hide(roulette);
            hide(heading);
            show(result);
            if (button) {
                window.setTimeout(function () { button.disabled = false; }, specialResultTime);
            } else {
                window.setTimeout(advance, resultTime);
            }
        }, landingTime);
    }

    function needsSpecialResult(item) {
        return item.knife || item.tier === "legendary";
    }

    function showBatchSpecial(item) {
        var banner = text("div", item.knife ? "ВЫПАЛ НОЖ" : "ЛЕГЕНДАРНЫЙ СКИН");
        banner.className = "batch-banner";
        resultContent.insertBefore(banner, resultContent.firstChild);
        var button = text("button", sequenceIndex + 1 < fastGroups.length ? "Продолжить открытие" : "Завершить");
        button.type = "button";
        button.className = "batch-continue";
        button.disabled = true;
        button.onclick = function () {
            button.disabled = true;
            advance();
        };
        resultContent.appendChild(button);
        return button;
    }

    function showSpecialResult(item) {
        result.className += " special-result " + item.tier;
        var banner = text("div", item.knife ? "ВЫПАЛ НОЖ" : "ЛЕГЕНДАРНЫЙ СКИН");
        banner.className = "special-banner";
        resultContent.insertBefore(banner, resultContent.firstChild);
        var button = text("button", sequenceIndex + 1 < sequenceItems.length ? "Продолжить открытие" : "Завершить");
        button.type = "button";
        button.className = "special-continue";
        button.disabled = true;
        button.onclick = function () {
            button.disabled = true;
            advance();
        };
        resultContent.appendChild(button);
        return button;
    }

    function rebuildRails(group) {
        for (var i = 0; i < rails.length; i++) {
            if (i < group.length) {
                rails[i].items = sequenceItems[group[i]];
            } else if (rails[i].roller.parentNode) {
                rails[i].roller.parentNode.removeChild(rails[i].roller);
            }
        }
        rails.length = group.length;
        for (var j = 0; j < rails.length; j++) {
            rails[j].first = -1;
            while (rails[j].rail.firstChild) rails[j].rail.removeChild(rails[j].rail.firstChild);
        }
    }

    function showOpeningSummary() {
        var savedItems = [], savedCount = 0, sales = 0, proceeds = 0, featured = null, featuredRank = -1;
        var ranks = {common: 0, rare: 1, epic: 2, legendary: 3};
        for (var i = 0; i < winners.length; i++) {
            var item = winners[i], credit = Number(credits[i]);
            var rank = item.knife ? 4 : ranks[item.tier];
            if (rank > featuredRank) {
                featured = item;
                featuredRank = rank;
            }
            if (credit > 0) {
                sales++;
                proceeds += credit;
                continue;
            }
            savedCount++;
            var index = 0;
            while (index < savedItems.length && savedItems[index].item !== item) index++;
            if (index === savedItems.length) savedItems.push({item: item, count: 0});
            savedItems[index].count++;
        }

        renderOpeningSummary(winners.length, savedItems, savedCount, sales, proceeds, featured, tokens);
    }

    function showBulkSummary(data) {
        if (typeof caseCards === "undefined" || typeof caseNames === "undefined") return false;
        var caseId = Number(data[1]), opened = Number(data[2]), sales = Number(data[3]);
        var proceeds = Number(data[4]), featured = caseCards[Number(data[5])];
        var packet = data[6], kept = [], savedCount = 0;
        if (!caseNames[caseId] || !featured || opened < 201 || opened > 1000 || sales > opened
            || packet.length % 4 || packet.length > caseCards.length * 4) return false;
        for (var i = 0; i < packet.length; i += 4) {
            var skin = alphabet.indexOf(packet.charAt(i)) * alphabet.length + alphabet.indexOf(packet.charAt(i + 1));
            var count = alphabet.indexOf(packet.charAt(i + 2)) * alphabet.length + alphabet.indexOf(packet.charAt(i + 3));
            if (!caseCards[skin] || count < 1) return false;
            kept.push({item: caseCards[skin], count: count});
            savedCount += count;
        }
        if (savedCount + sales !== opened) return false;
        var useTokens = typeof caseTokenGroups !== "undefined" && caseTokenGroups[caseId] === true;
        renderOpeningSummary(opened, kept, savedCount, sales, proceeds, featured, useTokens);
        return true;
    }

    function renderOpeningSummary(opened, savedItems, savedCount, sales, proceeds, featured, useTokens) {
        var summary = document.getElementById("opening-summary");
        document.getElementById("summary-opened").textContent = "Открыто кейсов · " + opened;
        var collection = document.getElementById("summary-collection");
        var cards = document.getElementById("summary-cards");
        document.getElementById("summary-kept").textContent = "В инвентаре · " + savedCount;
        if (!savedCount) collection.appendChild(text("p", "Все выпавшие скины проданы автоматически."));
        for (var j = 0; j < savedItems.length; j++) {
            var entry = savedItems[j];
            var tile = card(entry.item, true);
            if (entry.item === featured) tile.className += " summary-featured";
            if (entry.item.knife) tile.className += " history-knife";
            if (entry.count > 1) tile.lastChild.textContent += " · ×" + entry.count;
            cards.appendChild(tile);
        }
        var mostRare = document.getElementById("summary-featured");
        mostRare.className += " " + (featured.knife ? "history-knife" : featured.tier);
        mostRare.appendChild(text("span", featured.weapon + " · " + featured.name));
        document.getElementById("summary-credit").textContent = (proceeds ? "+" : "")
            + String(proceeds).replace(/\B(?=(\d{3})+$)/g, "\u00a0") + (useTokens ? " жет." : " снеж.");
        document.getElementById("summary-sold").textContent = "Продано скинов · " + sales;
        hide(document.getElementById("reveal-scene"));
        document.body.className += " contents-mode";
        show(summary);
    }

    function advance() {
        hide(result);
        result.className = result.className.replace(/\s+(special-result|batch-special|epic|legendary)\b/g, "");
        show(heading);
        if (fast && ++sequenceIndex < fastGroups.length) {
            rebuildRails(fastGroups[sequenceIndex]);
            openBox();
        } else if (!fast && sequence && ++sequenceIndex < sequenceItems.length) {
            rails[0].items = sequenceItems[sequenceIndex];
            openBox();
        } else if (winners.length > 1) {
            showOpeningSummary();
        } else {
            heading.textContent = headingText;
            show(saved);
        }
    }

    function spin() {
        hide(intro);
        spinPosition = 0;
        if (sequence) {
            while (rails[0].rail.firstChild) rails[0].rail.removeChild(rails[0].rail.firstChild);
        }
        show(roulette);
        sizeRails();
        window.addEventListener("resize", queueResize, false);
        animate(spinTime, function (progress) {
            var left = 1 - progress;
            spinPosition = 0.14 * progress + 0.86 * (1 - left * left * left);
            placeRails();
        }, stop);
    }

    var lid = intro.getElementsByClassName("lid")[0];
    var box = intro.getElementsByClassName("box")[0];
    var wash = document.getElementById("opening-wash");
    var aura = intro.getElementsByClassName("box-aura")[0];
    var glow = intro.getElementsByClassName("glow")[0];
    var seam = intro.getElementsByClassName("box-seam")[0];
    var sparks = intro.getElementsByClassName("box-sparks")[0].children;
    var sparkX = [-116, -87, -56, -34, -12, 18, 39, 59, 87, 116];
    var sparkY = [-17, -45, -70, -94, -56, -88, -68, -93, -49, -20];
    // Theme, emblem, light, shadow, trim, lid drift/lift/turn, release point and spark spread.
    var themes = [
        ["m4a1", "M4A1", "#496b7c", "#15272e", "#97ddeb", 24, 49, -14, .16, 1, .8],
        ["ak47", "AK-47", "#8b5635", "#3b2218", "#edb279", -27, 48, 27, .19, .9, 1.02],
        ["glock", "GLOCK", "#716487", "#252537", "#d2a9fa", 32, 51, -28, .08, 1.13, .67],
        ["deagle", "DEAGLE", "#84613d", "#302317", "#ffda8a", 18, 64, 19, .2, .75, 1.12],
        ["awp", "AWP", "#42656a", "#12282b", "#7bf2ce", -20, 40, -6, .1, .91, .94],
        ["usp", "USP", "#663954", "#2c1a30", "#f0a8cf", 33, 43, 9, .13, .86, .8],
        ["ct", "CT", "#4a6379", "#192a3c", "#8bdbff", 30, 46, -6, .18, 1.15, .58],
        ["t", "T", "#745233", "#392719", "#ffc276", -40, 58, 36, .22, .93, .86],
        ["sniper", "⊕", "#474457", "#1f1d2a", "#ff7495", 0, 67, 3, .07, .55, 1.28],
        ["palette", "◇", "#6469bb", "#292650", "#b1fff1", 74, 28, -12, .1, 1.32, .65],
        ["heritage", "◆", "#8b6048", "#4a292b", "#ffdc87", 0, 59, -16, .24, .8, 1.14]
    ];
    var theme = themes[caseId] || themes[0];
    var scene = document.getElementById("reveal-scene");
    scene.setAttribute("data-case-theme", theme[0]);
    scene.style.setProperty("--case-light", theme[2]);
    scene.style.setProperty("--case-dark", theme[3]);
    scene.style.setProperty("--case-trim", theme[4]);
    box.getElementsByClassName("crate")[0].setAttribute("data-mark", theme[1]);

    function openBox() {
        if (sequence) {
            heading.textContent = headingText + " · " + (sequenceIndex + 1)
                + "/" + (fast ? fastGroups.length : sequenceItems.length);
        }
        show(intro);
        animate(openingTime, function (progress) {
            var release = Math.max(0, (progress - theme[8]) / (1 - theme[8]));
            var lift = 1 - Math.pow(1 - release, 3);
            var flash = Math.sin(Math.PI * release);
            var bloom = Math.pow(flash, 1.3);
            lid.style.top = (16 - theme[6] * lift) + "px";
            lid.style.opacity = String(1 - .45 * release * release);
            if (transformProperty) {
                box.style[transformProperty] = "scale(" + (1 - .10 * Math.sin(Math.PI * progress) + .14 * lift) + ")";
                lid.style[transformProperty] = "translateX(" + (theme[5] * lift) + "px) rotate(" + (theme[7] * lift) + "deg)";
                glow.style[transformProperty] = "scale(" + (.7 + .65 * lift) + ")";
                aura.style[transformProperty] = "scale(" + (.45 + 2.5 * lift) + ")";
            }
            wash.style.opacity = String(.60 * bloom);
            aura.style.opacity = String(flash * (1 - .45 * release));
            glow.style.opacity = String(flash);
            seam.style.opacity = String(flash);
            for (var i = 0; i < sparks.length; i++) {
                sparks[i].style.left = (sparkX[i] * lift * theme[9]) + "px";
                sparks[i].style.top = (sparkY[i] * lift * theme[10] + 14 * release * release) + "px";
                sparks[i].style.opacity = String(flash * (i % 2 ? .95 : .68));
            }
        }, function () {
            wash.style.opacity = "0";
            spin();
        });
    }
    openBox();
}());
