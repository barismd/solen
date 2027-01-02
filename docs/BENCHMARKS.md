# Benchmarks

Solen beside Safari on the same iPad, on the same night. Solen's best is **Speedometer 3.1**, the benchmark that uses real web apps: 36.5 against 31.3. In the others Safari is ahead, and every run of this version is written here.

| Benchmark | Measures | Solen | Safari | Solen against Safari |
| --- | --- | ---: | ---: | ---: |
| [Speedometer 3.1](https://browserbench.org/Speedometer3.1/) | how fast web apps answer: lists, editors, charts, news pages | 36.5 | 31.3 | +17 % |
| [MotionMark 1.3.1](https://browserbench.org/MotionMark1.3.1/) | how much can move at 60 pictures a second | 4,625 | 5,921 | −22 % |
| [JetStream 3](https://browserbench.org/JetStream3.0/) | JavaScript and WebAssembly | 228.5 | 272.8 | −16 % |
| [Octane 2.0](https://chromium.github.io/octane/) | JavaScript, an older collection | 80,512 | 89,022 | −10 % |
| [Kraken 1.1](https://mozilla.github.io/krakenbenchmark.mozilla.org/kraken-1.1/driver.html) | JavaScript, an older collection; milliseconds, less is better | 412 | 356 | −14 % |

Each number is the median of the runs below. For Kraken less is better, and the last column takes that into account.

## Conditions

| | |
| --- | --- |
| Device | iPad (A16), iPadOS 27.3.1, on its charger, landscape, page of 1180 × 688 points, 60 pictures a second |
| Solen | 0.6, inside LiveContainer, **Fast Mode on**, uBlock Origin Lite on |
| Safari | the one of iPadOS 27.3.1 |
| Pages | the official ones on the internet, unchanged, in a normal tab |
| Date | 31 December 2026 and 1 January 2027 |

About a minute lay between the runs so that the iPad could cool. Solen was started once, before the first run, and not again in between.

## All runs

| Benchmark | Solen, run after run | Safari, run after run |
| --- | --- | --- |
| Speedometer 3.1 | 29.4 · 36.5 · 37.6 | 34.7 · 30.7 · 31.0 · 34.8 · 31.3 |
| MotionMark 1.3.1 | 4,760 · 4,625 · 4,548 | 5,941 · 5,883 · 5,921 |
| JetStream 3 | 216.1 · 225.7 · 232.2 · 231.8 · 225.6 · 231.3 | 269.8 · 271.9 · 278.3 · 273.7 |
| Octane 2.0 | 72,848 · 80,512 · 83,696 | 89,104 · 90,147 · 88,940 · 88,849 |
| Kraken 1.1 | 628 · 412 · 390 | 353 · 356 · 356 · 367 |

Solen's first runs are slower. In Fast Mode every piece of compiled code has to be signed before iOS runs it, and Solen keeps signed code for the next time. After a new installation it therefore gets faster over the first runs; the medians contain the slow ones as well.

Safari started its first three runs of JetStream by the address (`startAutomatically`), about which JetStream warns; the fourth was started with the button and lies between them.

## Parts

The parts of one run each: of Solen the middle one of three, for JetStream the last; of Safari the one whose parts were read.

### Speedometer 3.1

Milliseconds for each app, less is better.

| Part | Solen | Safari | Solen against Safari |
| --- | ---: | ---: | ---: |
| TodoMVC-JavaScript-ES5 | 39.3 | 35.8 | −9 % |
| TodoMVC-JavaScript-ES6-Webpack-Complex-DOM | 27.1 | 40.4 | +49 % |
| TodoMVC-WebComponents | 13.0 | 16.4 | +26 % |
| TodoMVC-React-Complex-DOM | 28.7 | 32.6 | +13 % |
| TodoMVC-React-Redux | 29.8 | 31.6 | +6 % |
| TodoMVC-Backbone | 17.2 | 21.5 | +26 % |
| TodoMVC-Angular-Complex-DOM | 27.2 | 33.2 | +22 % |
| TodoMVC-Vue | 15.7 | 20.8 | +33 % |
| TodoMVC-jQuery | 82.9 | 100.1 | +21 % |
| TodoMVC-Preact-Complex-DOM | 11.2 | 13.8 | +23 % |
| TodoMVC-Svelte-Complex-DOM | 8.1 | not read |  |
| TodoMVC-Lit-Complex-DOM | 12.4 | not read |  |
| NewsSite-Next | 49.6 | 55.2 | +11 % |
| NewsSite-Nuxt | 41.5 | 53.4 | +29 % |
| Editor-CodeMirror | 21.2 | 23.9 | +13 % |
| Editor-TipTap | 49.3 | 47.7 | −3 % |
| Charts-observable-plot | 42.6 | 45.8 | +7 % |
| Charts-chartjs | 44.0 | 34.8 | −21 % |
| React-Stockcharts-SVG | 59.7 | 73.7 | +23 % |
| Perf-Dashboard | 32.7 | 38.0 | +16 % |

### MotionMark 1.3.1

| Part | Solen | Safari | Solen against Safari |
| --- | ---: | ---: | ---: |
| Multiply | 4,736 | 5,134 | −8 % |
| Canvas Arcs | 23,204 | 15,477 | +50 % |
| Leaves | 3,150 | 4,241 | −26 % |
| Paths | 40,278 | 30,258 | +33 % |
| Canvas Lines | 28,673 | 69,691 | −59 % |
| Images | 603 | 861 | −30 % |
| Design | 304 | 554 | −45 % |
| Suits | 2,862 | 4,458 | −36 % |

### JetStream 3

Solen is faster in 16 of 77 parts.

<details><summary>All 77 parts</summary>

| Part | Solen | Safari | Solen against Safari |
| --- | ---: | ---: | ---: |
| 8bitbench-wasm | 21.8 | 31.7 | −31 % |
| acorn-wtb | 72.6 | 73.2 | −1 % |
| ai-astar | 832.2 | 889.6 | −6 % |
| Air | 800.4 | 820.6 | −2 % |
| argon2-wasm | 164.2 | 260.3 | −37 % |
| async-fs | 357.7 | 477.3 | −25 % |
| babel-minify-wtb | 126.2 | 131.5 | −4 % |
| babel-wtb | 168.1 | 145.3 | +16 % |
| Babylon | 1,227.5 | 1,040.8 | +18 % |
| babylon-wtb | 105.1 | 103.1 | +2 % |
| babylonjs-scene-es6 | 85.4 | 67.5 | +27 % |
| babylonjs-startup-es6 | 37.2 | 38.7 | −4 % |
| Basic | 758.5 | 928.2 | −18 % |
| bigint-noble-ed25519 | 115.3 | 197.8 | −42 % |
| bomb-workers | 56.4 | 58.9 | −4 % |
| Box2D | 452.9 | 565.9 | −20 % |
| cdjs | 280.5 | 137.3 | +104 % |
| chai-wtb | 312.1 | 410.6 | −24 % |
| crypto | 1,152.3 | 1,949.2 | −41 % |
| Dart-flute-todomvc-wasm | 42.3 | 62.6 | −32 % |
| delta-blue | 1,338.8 | 1,384.2 | −3 % |
| dotnet-aot-wasm | 29.6 | 41.8 | −29 % |
| dotnet-interp-wasm | 11.7 | 19.0 | −38 % |
| doxbee-async | 1,134.4 | 1,123.3 | +1 % |
| doxbee-promise | 701.3 | 730.3 | −4 % |
| earley-boyer | 1,030.1 | 907.9 | +13 % |
| espree-wtb | 76.2 | 103.4 | −26 % |
| esprima-next-wtb | 107.5 | 114.6 | −6 % |
| first-inspector-code-load | 347.5 | 413.6 | −16 % |
| FlightPlanner | 1,207.3 | 1,294.2 | −7 % |
| gaussian-blur | 465.7 | 584.3 | −20 % |
| gbemu | 115.8 | 165.1 | −30 % |
| hash-map | 797.6 | 611.2 | +30 % |
| j2cl-box2d-wasm | 158.4 | 211.7 | −25 % |
| js-tokens | 332.5 | 414.1 | −20 % |
| jsdom-d3-startup | 22.4 | 24.4 | −8 % |
| json-parse-inspector | 408.1 | 933.4 | −56 % |
| json-stringify-inspector | 773.8 | 1,256.2 | −38 % |
| Kotlin-compose-wasm | 6.1 | 8.6 | −29 % |
| lazy-collections | 322.0 | 409.1 | −21 % |
| mandreel | 133.3 | 171.2 | −22 % |
| ML | 142.2 | 157.3 | −10 % |
| mobx-startup | 181.7 | 256.0 | −29 % |
| multi-inspector-code-load | 597.6 | 638.5 | −6 % |
| navier-stokes | 856.8 | 791.5 | +8 % |
| octane-code-load | 1,533.2 | 1,764.2 | −13 % |
| OfflineAssembler | 296.4 | 368.1 | −19 % |
| pdfjs | 266.9 | 299.7 | −11 % |
| postcss-wtb | 40.7 | 51.7 | −21 % |
| prettier-wtb | 64.6 | 97.8 | −34 % |
| prismjs-startup-es6 | 378.6 | 493.8 | −23 % |
| proxy-mobx | 1,456.2 | 2,260.1 | −36 % |
| proxy-vue | 1,025.2 | 1,354.7 | −24 % |
| raytrace | 679.7 | 663.4 | +2 % |
| raytrace-private-class-fields | 556.1 | 536.0 | +4 % |
| raytrace-public-class-fields | 635.1 | 646.2 | −2 % |
| regexp-octane | 718.7 | 823.1 | −13 % |
| richards | 908.5 | 905.9 | +0 % |
| richards-wasm | 221.4 | 266.3 | −17 % |
| segmentation | 87.8 | 76.2 | +15 % |
| source-map-wtb | 272.9 | 421.4 | −35 % |
| splay | 196.4 | 501.8 | −61 % |
| sqlite3-wasm | 66.9 | 114.4 | −42 % |
| stanford-crypto-aes | 526.2 | 553.7 | −5 % |
| stanford-crypto-pbkdf2 | 1,140.8 | 1,389.0 | −18 % |
| stanford-crypto-sha256 | 1,010.6 | 1,514.3 | −33 % |
| Sunspider | 889.8 | 1,080.3 | −18 % |
| sync-fs | 482.8 | 457.8 | +5 % |
| threejs | 110.1 | 115.5 | −5 % |
| transformersjs-bert-wasm | 47.9 | 65.1 | −26 % |
| tsf-wasm | 180.4 | 183.9 | −2 % |
| typescript-lib | 7.5 | 7.3 | +2 % |
| UniPoker | 917.4 | 1,023.3 | −10 % |
| validatorjs | 502.6 | 596.4 | −16 % |
| web-ssr | 392.3 | 253.3 | +55 % |
| WSL | 6.0 | 8.1 | −26 % |
| zlib-wasm | 74.3 | 116.2 | −36 % |

</details>

### Octane 2.0

| Part | Solen | Safari | Solen against Safari |
| --- | ---: | ---: | ---: |
| Richards | 46,041 | 51,541 | −11 % |
| Deltablue | 139,840 | 89,597 | +56 % |
| Crypto | 69,739 | 86,679 | −20 % |
| Raytrace | 170,419 | 195,727 | −13 % |
| EarleyBoyer | 118,456 | 105,340 | +12 % |
| Regexp | 15,985 | 21,867 | −27 % |
| Splay | 27,845 | 58,875 | −53 % |
| SplayLatency | 20,429 | 57,601 | −65 % |
| NavierStokes | 44,965 | 36,878 | +22 % |
| pdf.js | 112,611 | 100,237 | +12 % |
| Mandreel | 80,712 | 91,568 | −12 % |
| MandreelLatency | 207,717 | 127,826 | +62 % |
| GB Emulator | 132,350 | 175,431 | −25 % |
| CodeLoad | 160,084 | 92,663 | +73 % |
| Box2DWeb | 135,006 | 147,624 | −9 % |
| zlib | 81,328 | 112,779 | −28 % |
| Typescript | 154,179 | 186,958 | −18 % |

### Kraken 1.1

Milliseconds, less is better.

| Part | Solen | Safari | Solen against Safari |
| --- | ---: | ---: | ---: |
| ai | 46.8 | 70.7 | +51 % |
| audio | 105.3 | 109.5 | +4 % |
| imaging | 148.8 | 99.2 | −33 % |
| json | 17.2 | 14.7 | −15 % |
| stanford | 93.9 | 72.9 | −22 % |

## Measure it yourself

Turn on Fast Mode, close the other tabs, let the device cool, and run each benchmark at least three times. In Normal mode, without Fast Mode, V8 only interprets, and all benchmarks for JavaScript are several times slower.
