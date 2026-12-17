// Replaces the server round trips of the old CakePHP frontend.
(function () {
    // detect.js posted the window width to /detects/setIsMobile and reloaded when the server-side
    // mobile flag changed. The static site picks the bundle in the browser (see _layouts/default.html),
    // so only reload when the window crosses the 768px breakpoint.
    vow.Detect = {
        initIsMobileListener: function () {
            $(window).on('resize orientationchange', vow.Helper.debounce(function () {
                if ((window.innerWidth < 768) !== window.vowStatic.isMobile) {
                    document.location.reload();
                }
            }, 200));
        },
        setIsMobile: function () {}
    };
})();
