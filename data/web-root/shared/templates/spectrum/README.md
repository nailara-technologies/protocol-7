# spectrum page templates

dark, self-contained pages on the spectrum base style. no CDN, no external fonts or scripts. copy the page you need
together with the shared files, keeping these relative paths :

- `../components/spectrum.css` [ palette + content components ]
- `../components/spectrum-forms.css` [ form controls, settings page only ]
- `spectrum-page.css` [ page chrome : sticky header, action bar, stat tiles, panels, data table ]
- `spectrum-chart.js` [ line, bar, doughnut canvas charts, dashboards only ]

| copy this | for |
|---|---|
| `settings-page.html` | installer \ settings pages : sticky glass header, quick-nav pills, sections of form rows, sticky action bar |
| `dashboard-page.html` | dashboards : stat tiles, two chart panels, a table panel |
| `token-usage.html` | a finished example on the dashboard skeleton, with a doughnut panel and sample data |

chart use : `SpectrumChart.line( canvas, { labels, series: [ { name, data, dashed } ] } )`, `.bar( canvas, { labels, series } )`,
`.doughnut( canvas, { labels, data } )`. colours come from the palette custom properties at draw time.
