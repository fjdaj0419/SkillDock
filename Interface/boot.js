"use strict";
try {
    if (localStorage.getItem("skilldock.themeMode") === "dark") {
        document.documentElement.dataset.theme = "dark";
    }
} catch {}
