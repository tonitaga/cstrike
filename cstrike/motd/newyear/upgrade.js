(function () {
    "use strict";
    var request = /^#!upgrade;(\d+);(\d+);(\d+);(\d);(\d+);(\d+);(\d+);(\d+);(\d+)$/.exec(location.hash);
    if (!request || typeof caseCards === "undefined") return;

    var skin = Number(request[1]), stake = Number(request[2]), multiplier = Number(request[3]),
        won = request[4] === "1", win = Number(request[5]), balance = Number(request[6]),
        spinTime = Number(request[7]), sector = Number(request[8]), tokens = request[9] === "1";
    var currency = tokens ? "жетонов" : "снежинок";
    var item = caseCards[skin];

    function fail() {
        var stage = document.getElementById("upgrade-stage");
        stage.innerHTML = "<div class='upgrade-middle'><div class='upgrade-error'><p>Страница апгрейда недоступна.</p><p>Закрой окно — результат уже применён в игре.</p></div></div>";
        stage.className = "upgrade-stage";
    }

    if (!item || !item.image || spinTime < 1000 || spinTime > 15000 || stake <= 0
        || sector < 1 || sector > 359) {
        fail();
        return;
    }

    function hideById(id) {
        var element = document.getElementById(id);
        if (element && !/\bhidden\b/.test(element.className)) element.className += " hidden";
    }
    hideById("intro");
    hideById("roulette");
    hideById("result");
    hideById("saved");
    var pageHeading = document.getElementsByTagName("h1")[0];
    if (pageHeading && pageHeading.id !== "upgrade-title" && !/\bhidden\b/.test(pageHeading.className)) {
        pageHeading.className += " hidden";
    }

    var stage = document.getElementById("upgrade-stage");
    stage.className = "upgrade-stage";

    var image = item.image.indexOf("?") >= 0 ? item.image : item.image + "?v=13";

    function fillCard(prefix, amount) {
        var picture = document.getElementById("upgrade-" + prefix + "-img");
        picture.src = image;
        picture.alt = item.weapon + " · " + item.name;
        document.getElementById("upgrade-" + prefix + "-name").textContent = item.name;
        document.getElementById("upgrade-" + prefix + "-weapon").textContent = item.weapon + " · " + item.rarity;
        document.getElementById("upgrade-" + prefix + "-amount").textContent = amount;
    }

    function format(value) {
        return value.toLocaleString("ru-RU");
    }

    fillCard("bet", format(stake) + " " + currency);
    fillCard("prize", "+" + format(win) + " " + currency);

    // Fill the whole MOTD window: the wheel takes the free space, cards hug the sides.
    var betCard = document.getElementById("upgrade-bet");
    var prizeCard = document.getElementById("upgrade-prize");
    var ringBox = document.getElementById("upgrade-ring");
    var hubValue = document.getElementById("upgrade-percent");

    function layout() {
        var width = document.documentElement.clientWidth || 640;
        var height = document.documentElement.clientHeight || 420;
        var gap = Math.round(Math.min(24, Math.max(8, width * 0.02)));
        var cardWidth = Math.round(Math.max(120, Math.min(width * 0.2, 210)));
        var ringSize = Math.round(Math.max(170,
            Math.min(height * 0.56, width - 2 * cardWidth - 4 * gap - 2, 440)));
        betCard.style.width = prizeCard.style.width = cardWidth + "px";
        betCard.style.margin = prizeCard.style.margin = "0 " + gap + "px";
        ringBox.style.width = ringBox.style.height = ringSize + "px";
        ringBox.style.margin = "0 " + gap + "px";
        hubValue.style.fontSize = Math.round(ringSize * 0.135) + "px";
    }
    layout();
    window.onresize = layout;

    var multiplierText = multiplier % 100 ? (multiplier / 100).toFixed(1) : String(multiplier / 100);
    document.getElementById("upgrade-title").textContent = "АПГРЕЙД СКИНА · x" + multiplierText;

    // The green wedge starts at 12 o'clock and spans exactly the real win chance.
    // Drawn as two SVG arcs: stroke-dasharray works in the in-game browser (IE9+),
    // unlike conic-gradient used on desktop browsers only.
    var circumference = 2 * Math.PI * 78;
    var winLength = circumference * sector / 360;
    document.getElementById("upgrade-win-arc").setAttribute("stroke-dasharray",
        winLength.toFixed(2) + " " + circumference.toFixed(2));
    var loseArc = document.getElementById("upgrade-lose-arc");
    loseArc.setAttribute("stroke-dasharray", circumference.toFixed(2) + " " + circumference.toFixed(2));
    loseArc.setAttribute("stroke-dashoffset", String(-winLength));

    var chance = sector / 3.6;
    document.getElementById("upgrade-percent").textContent =
        (chance % 1 ? chance.toFixed(2) : String(Math.round(chance))) + "%";

    var arrowGroup = document.getElementById("upgrade-arrow-g");
    var started = Date.now();
    var lastDeg = -1;

    // The backend decided the outcome; the page picks its own random stop point inside
    // that sector (kept away from the edges) and spins exactly eight full turns to it.
    var rest = 360 - sector, margin = 0.12;
    var stopDeg, spinDeg;
    if (won) {
        stopDeg = Math.round(sector * margin + Math.random() * sector * (1 - 2 * margin));
    } else {
        stopDeg = Math.round(sector + rest * margin + Math.random() * rest * (1 - 2 * margin));
    }
    spinDeg = 8 * 360 + stopDeg;

    // A fixed 25 ms timer keeps repaints cheap in the old in-game engine; the DOM is
    // only touched when the rounded angle actually changes.
    function frameStep() {
        var progress = Math.min(1, (Date.now() - started) / spinTime);
        var eased = 1 - (1 - progress) * (1 - progress) * (1 - progress) * (1 - progress);
        var deg = progress === 1 ? stopDeg : Math.round(spinDeg * eased);
        if (deg !== lastDeg) {
            lastDeg = deg;
            arrowGroup.setAttribute("transform", "rotate(" + deg + " 100 100)");
        }
        if (progress >= 1) {
            window.clearInterval(timer);
            window.setTimeout(showFinal, 350);
        }
    }
    var timer = window.setInterval(frameStep, 25);

    function showFinal() {
        var banner = document.getElementById("upgrade-final-banner");
        var detail = document.getElementById("upgrade-final-detail");
        if (won) {
            banner.textContent = "ПОЛУЧИЛОСЬ";
            banner.className = "upgrade-final-banner win";
            detail.textContent = "+" + format(win) + " " + currency + " · Баланс: " + format(balance);
        } else {
            banner.textContent = "НЕ ПОЛУЧИЛОСЬ";
            banner.className = "upgrade-final-banner lose";
            detail.textContent = "Ставка «" + item.name + "» (" + format(stake) + " " + currency + ") потеряна";
        }
        document.getElementById("upgrade-final").className = "upgrade-final";
    }
}());
