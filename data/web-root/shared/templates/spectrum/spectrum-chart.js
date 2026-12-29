/* spectrum-chart.js -- tiny local canvas charts for the spectrum page templates
 * line, bar and doughnut, axes, hover value, no dependencies, no network.
 * colours are read from the css custom properties at draw time, so a palette
 * change in spectrum.css reaches the charts without touching this file.
 *
 *   SpectrumChart.line( canvas, { labels: [..], series: [ { name, data: [..], dashed: false } ] } )
 *   SpectrumChart.bar(  canvas, { labels: [..], series: [ { name, data: [..] } ] } )
 *   SpectrumChart.doughnut( canvas, { labels: [..], data: [..] } )
 */
(function (global) {
    'use strict';

    var PALETTE_VARS = ['--spectrum-near', '--spectrum-far', '--accent-cutout', '--ok-green',
        '--glow-fusion', '--warn-amber', '--spectrum-mid', '--edge-secondary'];

    function css(name, fallback) {
        var v = getComputedStyle(document.documentElement).getPropertyValue(name).trim();
        return v || fallback;
    }

    function palette() {
        return PALETTE_VARS.map(function (n) { return css(n, '#5092ff'); });
    }

    /* #rgb \ #rrggbb to rgba string, anything else is returned as is */
    function alpha(color, a) {
        var m = /^#([0-9a-f]{6})$/i.exec(color);
        if (!m) return color;
        var n = parseInt(m[1], 16);
        return 'rgba(' + (n >> 16) + ',' + ((n >> 8) & 255) + ',' + (n & 255) + ',' + a + ')';
    }

    function fmt(v) {
        return Math.round(v).toLocaleString();
    }

    /* round axis maximum and step */
    function niceScale(max) {
        if (!(max > 0)) return { max: 1, step: 0.25 };
        var raw = max / 4, mag = Math.pow(10, Math.floor(Math.log10(raw)));
        var norm = raw / mag, step = (norm <= 1 ? 1 : norm <= 2 ? 2 : norm <= 5 ? 5 : 10) * mag;
        return { max: Math.ceil(max / step) * step, step: step };
    }

    function setup(canvas, draw, hit) {
        var state = { hover: null };
        var ctx = canvas.getContext('2d');
        var font = css('--chart-font', "-apple-system, 'Segoe UI', Roboto, Arial, sans-serif");

        function render() {
            var r = canvas.getBoundingClientRect(), dpr = window.devicePixelRatio || 1;
            canvas.width = Math.max(1, Math.round(r.width * dpr));
            canvas.height = Math.max(1, Math.round(r.height * dpr));
            ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
            ctx.clearRect(0, 0, r.width, r.height);
            ctx.font = '11px ' + font;
            draw(ctx, r.width, r.height, state, palette());
        }

        canvas.addEventListener('mousemove', function (e) {
            var r = canvas.getBoundingClientRect();
            state.hover = hit(e.clientX - r.left, e.clientY - r.top, state);
            state.mx = e.clientX - r.left;
            state.my = e.clientY - r.top;
            render();
        });
        canvas.addEventListener('mouseleave', function () { state.hover = null; render(); });
        if (window.ResizeObserver) new ResizeObserver(render).observe(canvas);
        else window.addEventListener('resize', render);
        render();
        return { redraw: render };
    }

    /* hover box : lines is a list of [ colour, text ] */
    function tip(ctx, w, h, x, y, title, lines) {
        ctx.font = '12px ' + css('--chart-font', "-apple-system, 'Segoe UI', Roboto, Arial, sans-serif");
        var bw = Math.max(ctx.measureText(title).width, 0), i;
        for (i = 0; i < lines.length; i++) bw = Math.max(bw, ctx.measureText(lines[i][1]).width + 14);
        bw += 20;
        var bh = 14 + 17 * (lines.length + 1);
        var bx = x + 14 + bw > w ? x - 14 - bw : x + 14;
        var by = Math.min(Math.max(4, y - bh / 2), h - bh - 4);
        ctx.fillStyle = 'rgba(8, 4, 20, 0.96)';
        ctx.strokeStyle = alpha(css('--accent-cutout', '#70c0ff'), 0.45);
        ctx.lineWidth = 1;
        ctx.beginPath();
        ctx.roundRect ? ctx.roundRect(bx, by, bw, bh, 6) : ctx.rect(bx, by, bw, bh);
        ctx.fill();
        ctx.stroke();
        ctx.textAlign = 'left';
        ctx.textBaseline = 'middle';
        ctx.fillStyle = css('--text-primary', '#84a4f8');
        ctx.fillText(title, bx + 10, by + 15);
        for (i = 0; i < lines.length; i++) {
            ctx.fillStyle = lines[i][0];
            ctx.fillRect(bx + 10, by + 15 + 17 * (i + 1) - 4, 8, 8);
            ctx.fillText(lines[i][1], bx + 24, by + 15 + 17 * (i + 1));
        }
    }

    /* shared cartesian frame : axes, grid, labels, returns the plot box */
    function frame(ctx, w, h, cfg, ymax, ystep, nlabels, bandMode) {
        var box = { l: 54, r: w - 14, t: 14, b: h - 44 };
        var dim = css('--text-dim', '#4a62c8'), grid = 'rgba(80,128,255,0.12)';
        ctx.textBaseline = 'middle';
        ctx.textAlign = 'right';
        for (var v = 0; v <= ymax + ystep / 2; v += ystep) {
            var y = box.b - (v / ymax) * (box.b - box.t);
            ctx.strokeStyle = grid;
            ctx.lineWidth = 1;
            ctx.beginPath(); ctx.moveTo(box.l, y + 0.5); ctx.lineTo(box.r, y + 0.5); ctx.stroke();
            ctx.fillStyle = dim;
            ctx.fillText(fmt(v), box.l - 8, y);
        }
        ctx.strokeStyle = alpha(css('--edge-secondary', '#4080ff'), 0.45);
        ctx.beginPath(); ctx.moveTo(box.l + 0.5, box.t); ctx.lineTo(box.l + 0.5, box.b + 0.5); ctx.lineTo(box.r, box.b + 0.5); ctx.stroke();
        /* x labels, thinned so they never overlap */
        var n = cfg.labels.length, pw = box.r - box.l, every = Math.max(1, Math.ceil(n / Math.max(1, Math.floor(pw / 78))));
        ctx.textAlign = 'center';
        ctx.fillStyle = dim;
        for (var i = 0; i < n; i += every) {
            var x = bandMode ? box.l + pw * (i + 0.5) / n : box.l + (n > 1 ? pw * i / (n - 1) : pw / 2);
            ctx.fillText(cfg.labels[i], x, box.b + 16);
        }
        return box;
    }

    function maxOf(series) {
        var m = 0;
        series.forEach(function (s) { s.data.forEach(function (v) { if (v > m) m = v; }); });
        return m;
    }

    function line(canvas, cfg) {
        var n = cfg.labels.length;
        function xAt(box, i) { return box.l + (n > 1 ? (box.r - box.l) * i / (n - 1) : (box.r - box.l) / 2); }
        return setup(canvas, function (ctx, w, h, st, pal) {
            var sc = niceScale(maxOf(cfg.series));
            var box = st.box = frame(ctx, w, h, cfg, sc.max, sc.step, n, false);
            cfg.series.forEach(function (s, k) {
                var col = pal[k % pal.length];
                function yAt(v) { return box.b - (v / sc.max) * (box.b - box.t); }
                if (k === 0) {
                    var g = ctx.createLinearGradient(0, box.t, 0, box.b);
                    g.addColorStop(0, alpha(col, 0.28));
                    g.addColorStop(1, alpha(col, 0));
                    ctx.beginPath();
                    s.data.forEach(function (v, i) { i ? ctx.lineTo(xAt(box, i), yAt(v)) : ctx.moveTo(xAt(box, i), yAt(v)); });
                    ctx.lineTo(xAt(box, n - 1), box.b); ctx.lineTo(xAt(box, 0), box.b); ctx.closePath();
                    ctx.fillStyle = g; ctx.fill();
                }
                ctx.beginPath();
                s.data.forEach(function (v, i) { i ? ctx.lineTo(xAt(box, i), yAt(v)) : ctx.moveTo(xAt(box, i), yAt(v)); });
                ctx.strokeStyle = col; ctx.lineWidth = 2; ctx.lineJoin = 'round';
                ctx.setLineDash(s.dashed ? [6, 5] : []);
                ctx.shadowColor = col; ctx.shadowBlur = s.dashed ? 0 : 8;
                ctx.stroke();
                ctx.shadowBlur = 0; ctx.setLineDash([]);
                if (st.hover !== null) {
                    ctx.beginPath(); ctx.arc(xAt(box, st.hover), yAt(s.data[st.hover]), 4, 0, 6.2832);
                    ctx.fillStyle = css('--bg-deep', '#08030f'); ctx.fill();
                    ctx.strokeStyle = col; ctx.lineWidth = 2; ctx.stroke();
                }
            });
            /* legend, top right inside the plot */
            ctx.textAlign = 'right'; ctx.textBaseline = 'middle';
            var lx = box.r - 6;
            cfg.series.slice().reverse().forEach(function (s, k) {
                var col = pal[(cfg.series.length - 1 - k) % pal.length];
                var tw = ctx.measureText(s.name).width;
                ctx.fillStyle = css('--text-secondary', '#6a8cf0'); ctx.fillText(s.name, lx, box.t + 8);
                ctx.fillStyle = col; ctx.fillRect(lx - tw - 20, box.t + 4, 12, 8);
                lx -= tw + 34;
            });
            if (st.hover !== null) {
                var hx = xAt(box, st.hover);
                ctx.strokeStyle = alpha(css('--edge-active', '#80c0ff'), 0.4); ctx.lineWidth = 1;
                ctx.beginPath(); ctx.moveTo(hx + 0.5, box.t); ctx.lineTo(hx + 0.5, box.b); ctx.stroke();
                tip(ctx, w, h, hx, st.my, cfg.labels[st.hover], cfg.series.map(function (s, k) {
                    return [pal[k % pal.length], s.name + ' : ' + fmt(s.data[st.hover])];
                }));
            }
        }, function (x, y, st) {
            if (!st.box || x < st.box.l - 6 || x > st.box.r + 6 || n < 1) return null;
            var f = n > 1 ? (x - st.box.l) / (st.box.r - st.box.l) * (n - 1) : 0;
            return Math.min(n - 1, Math.max(0, Math.round(f)));
        });
    }

    function bar(canvas, cfg) {
        var n = cfg.labels.length, m = cfg.series.length;
        return setup(canvas, function (ctx, w, h, st, pal) {
            var sc = niceScale(maxOf(cfg.series));
            var box = st.box = frame(ctx, w, h, cfg, sc.max, sc.step, n, true);
            var band = (box.r - box.l) / n, bw = Math.min(54, band * 0.7 / m);
            cfg.series.forEach(function (s, k) {
                s.data.forEach(function (v, i) {
                    /* one hue per bar when there is a single series, one per series otherwise */
                    var col = pal[(m === 1 ? i : k) % pal.length];
                    var x = box.l + band * i + band / 2 - bw * m / 2 + bw * k;
                    var y = box.b - (v / sc.max) * (box.b - box.t);
                    var g = ctx.createLinearGradient(0, y, 0, box.b);
                    g.addColorStop(0, alpha(col, st.hover === i ? 0.9 : 0.65));
                    g.addColorStop(1, alpha(col, 0.18));
                    ctx.fillStyle = g;
                    ctx.fillRect(x, y, bw - 2, box.b - y);
                    ctx.strokeStyle = col; ctx.lineWidth = 1.5;
                    ctx.strokeRect(x + 0.5, y + 0.5, bw - 3, box.b - y - 1);
                });
            });
            if (st.hover !== null) {
                tip(ctx, w, h, st.mx, st.my, cfg.labels[st.hover], cfg.series.map(function (s, k) {
                    return [pal[(m === 1 ? st.hover : k) % pal.length], s.name + ' : ' + fmt(s.data[st.hover])];
                }));
            }
        }, function (x, y, st) {
            if (!st.box || x < st.box.l || x > st.box.r) return null;
            return Math.min(n - 1, Math.floor((x - st.box.l) / ((st.box.r - st.box.l) / n)));
        });
    }

    function doughnut(canvas, cfg) {
        var total = cfg.data.reduce(function (a, b) { return a + b; }, 0);
        return setup(canvas, function (ctx, w, h, st, pal) {
            var legendW = Math.min(150, w * 0.38);
            var cx = (w - legendW) / 2, cy = h / 2, R = Math.max(10, Math.min(cx, cy) - 10), r = R * 0.58;
            st.geo = { cx: cx, cy: cy, R: R, r: r };
            var a0 = -Math.PI / 2;
            cfg.data.forEach(function (v, i) {
                var a1 = a0 + (v / total) * Math.PI * 2, col = pal[i % pal.length];
                ctx.beginPath(); ctx.arc(cx, cy, st.hover === i ? R + 4 : R, a0, a1); ctx.arc(cx, cy, r, a1, a0, true); ctx.closePath();
                ctx.fillStyle = alpha(col, st.hover === i ? 0.85 : 0.6); ctx.fill();
                ctx.strokeStyle = col; ctx.lineWidth = 1.5; ctx.stroke();
                st.arcs = st.arcs || []; st.arcs[i] = [a0, a1];
                a0 = a1;
            });
            ctx.textAlign = 'left'; ctx.textBaseline = 'middle';
            cfg.labels.forEach(function (name, i) {
                var ly = cy - (cfg.labels.length * 10) + i * 20 + 10, lx = w - legendW + 6;
                ctx.fillStyle = pal[i % pal.length]; ctx.fillRect(lx, ly - 4, 10, 8);
                ctx.fillStyle = css('--text-secondary', '#6a8cf0'); ctx.fillText(name, lx + 16, ly);
            });
            if (st.hover !== null) {
                var v = cfg.data[st.hover];
                tip(ctx, w, h, st.mx, st.my, cfg.labels[st.hover], [[pal[st.hover % pal.length],
                    fmt(v) + ' : ' + (v / total * 100).toFixed(1) + '%']]);
            }
        }, function (x, y, st) {
            if (!st.geo || !st.arcs) return null;
            var dx = x - st.geo.cx, dy = y - st.geo.cy, d = Math.sqrt(dx * dx + dy * dy);
            if (d < st.geo.r || d > st.geo.R + 4) return null;
            var a = Math.atan2(dy, dx); if (a < -Math.PI / 2) a += Math.PI * 2;
            for (var i = 0; i < st.arcs.length; i++) if (a >= st.arcs[i][0] && a < st.arcs[i][1]) return i;
            return null;
        });
    }

    global.SpectrumChart = { line: line, bar: bar, doughnut: doughnut };
})(window);
