// Reads the text of a Hy-Tek results PDF in the browser, for the
// "Upload Hy-Tek results" screen. The app (Dart) only calls
// swimbasePickPdfText(), which opens the file picker and resolves to
// { name: "file.pdf", text: "...lines..." }, or null if nothing was picked.
//
// The PDF reader (pdf.js 3.11.174, Mozilla, Apache 2.0 licence) is in
// web/pdfjs/ and is loaded the first time it is needed, so it doesn't
// slow down opening the app.
(function () {
  var PDFJS_BASE = 'pdfjs/';
  var loading = null;

  function loadPdfJs() {
    if (typeof window !== 'undefined' && window.pdfjsLib) return Promise.resolve(window.pdfjsLib);
    if (loading) return loading;
    loading = new Promise(function (resolve, reject) {
      var s = document.createElement('script');
      s.src = PDFJS_BASE + 'pdf.min.js';
      s.onload = function () {
        window.pdfjsLib.GlobalWorkerOptions.workerSrc = PDFJS_BASE + 'pdf.worker.min.js';
        resolve(window.pdfjsLib);
      };
      s.onerror = function () {
        loading = null;
        reject(new Error('Could not load the PDF reader. Check the internet connection and try again.'));
      };
      document.head.appendChild(s);
    });
    return loading;
  }

  // ---- Turning positioned text pieces into lines ------------------------
  // items: [{str, x, y, w, size}] for one page (y grows upwards, as in PDF).

  function groupLines(items) {
    var sorted = items.slice().sort(function (a, b) { return b.y - a.y || a.x - b.x; });
    var lines = [];
    sorted.forEach(function (it) {
      var line = lines.length ? lines[lines.length - 1] : null;
      if (line && Math.abs(line.y - it.y) <= Math.max(1.5, it.size * 0.3)) {
        line.items.push(it);
      } else {
        lines.push({ y: it.y, items: [it] });
      }
    });
    return lines.map(function (line) {
      var parts = line.items.sort(function (a, b) { return a.x - b.x; });
      var out = '';
      var end = null;
      parts.forEach(function (it) {
        if (end !== null) {
          var gap = it.x - end;
          var charW = Math.max(it.size * 0.5, 1);
          if (gap > charW * 0.25) {
            out += ' '.repeat(Math.max(1, Math.min(40, Math.round(gap / charW))));
          } else if (/[A-Za-z.]$/.test(out) !== /^[A-Za-z]/.test(it.str) && /\S$/.test(out) && /^\S/.test(it.str)) {
            // A long name can run into the age ("Emmanuel17").
            out += ' ';
          }
        }
        out += it.str;
        end = it.x + it.w;
      });
      return out.replace(/\s+$/, '');
    });
  }

  var HEADER_RE = /^\(?\s*(#\s*\d+|Event\s+\d+)\b/i;

  // Some Hy-Tek reports print 2 or 3 columns side by side. Each column
  // starts at the x where its event titles ("#1 Boys 400 Meter IM",
  // "Event 12 ...") start, so the page is cut there and read one column
  // at a time.
  function columnStarts(items) {
    var xs = [];
    items.forEach(function (it) {
      if (HEADER_RE.test(it.str)) xs.push(it.x);
    });
    xs.sort(function (a, b) { return a - b; });
    var starts = [];
    xs.forEach(function (x) {
      if (!starts.length || x - starts[starts.length - 1] > 100) starts.push(x);
    });
    return starts;
  }

  // True when the page has result rows (a place number) starting at each
  // column start after the first, so a column layout seen on another page
  // fits this one too.
  function hasRowsAt(items, starts) {
    return starts.slice(1).every(function (s) {
      var n = 0;
      items.forEach(function (it) {
        if (/^\*?\d{1,3}$/.test(it.str.trim()) && it.x >= s - 3 && it.x <= s + 25) n++;
      });
      return n >= 3;
    });
  }

  // [docStarts]: the columns found on the page with the most of them.
  // Most pages of a 2-column report only have event titles in the left
  // column (the right column carries on an event), so they reuse those.
  function pageLines(items, docStarts) {
    items = items.filter(function (it) { return it.str.trim() !== ''; });
    var starts = columnStarts(items);
    if (starts.length < 2 && docStarts && docStarts.length >= 2 && hasRowsAt(items, docStarts)) {
      starts = docStarts;
    }
    if (starts.length < 2) return groupLines(items);

    // The page heading (club, HY-TEK line, meet name, "Results") spans the
    // whole page, so it is kept together above the columns.
    var top = -Infinity;
    items.forEach(function (it) {
      if (/HY-TEK/i.test(it.str)) top = Math.max(top, it.y);
    });
    var headBottom = Infinity;
    if (top > -Infinity) {
      headBottom = top - 30;
      items.forEach(function (it) {
        if (/^Results\b/i.test(it.str.trim()) && it.y < top && it.y > top - 60) {
          headBottom = Math.min(headBottom, it.y - 1);
        }
      });
    }
    var head = [];
    var columns = starts.map(function () { return []; });
    items.forEach(function (it) {
      if (it.y >= headBottom) { head.push(it); return; }
      var col = 0;
      for (var i = 0; i < starts.length; i++) if (it.x >= starts[i] - 3) col = i;
      columns[col].push(it);
    });
    var lines = groupLines(head);
    columns.forEach(function (c) { lines = lines.concat(groupLines(c)); });
    return lines;
  }

  function textFromPages(pages) {
    var docStarts = [];
    pages.forEach(function (items) {
      var starts = columnStarts(items.filter(function (it) { return it.str.trim() !== ''; }));
      if (starts.length > docStarts.length) docStarts = starts;
    });
    var text = pages
      .map(function (items) { return pageLines(items, docStarts); })
      .map(function (l) { return l.join('\n'); })
      .join('\n');
    // A Team Manager Seasonal Spreadsheet Report puts its times in
    // columns, so the app also needs where each word sits (read by
    // parseSeasonalReport in lib/hytek.dart).
    if (/Seasonal Spreadsheet Report/i.test(text)) {
      text += '\n' + SEASONAL_MARKER + JSON.stringify(wordsOf(pages));
    }
    return text;
  }

  var SEASONAL_MARKER = '@@SWIMHQ_PAGE_WORDS@@';

  function wordsOf(pages) {
    var round = function (n) { return Math.round(n * 10) / 10; };
    return pages.map(function (items) {
      return items.filter(function (it) { return it.str.trim() !== ''; }).map(function (it) {
        return [it.str, round(it.x), round(it.y), round(it.w)];
      });
    });
  }

  function readPdf(pdfjsLib, bytes) {
    return readItems(pdfjsLib, bytes).then(textFromPages);
  }

  // Every text piece with its place on the page, one list per page.
  function readItems(pdfjsLib, bytes) {
    return pdfjsLib.getDocument({ data: bytes, isEvalSupported: false }).promise.then(function (doc) {
      var jobs = [];
      for (var p = 1; p <= doc.numPages; p++) {
        jobs.push(doc.getPage(p).then(function (page) {
          return page.getTextContent().then(function (tc) {
            return tc.items.filter(function (it) { return typeof it.str === 'string'; }).map(function (it) {
              return {
                str: it.str,
                x: it.transform[4],
                y: it.transform[5],
                w: it.width,
                size: Math.abs(it.transform[3]) || Math.abs(it.transform[0]) || 8,
              };
            });
          });
        }));
      }
      return Promise.all(jobs);
    });
  }

  function pickFile(accept) {
    return new Promise(function (resolve) {
      var input = document.createElement('input');
      input.type = 'file';
      input.accept = accept || 'application/pdf,.pdf';
      input.style.display = 'none';
      var done = false;
      function finish(file) {
        if (done) return;
        done = true;
        input.remove();
        resolve(file);
      }
      input.addEventListener('change', function () { finish(input.files && input.files[0] ? input.files[0] : null); });
      input.addEventListener('cancel', function () { finish(null); });
      document.body.appendChild(input);
      input.click();
    });
  }

  function pickPdfText() {
    // Start loading the reader while the coach picks the file.
    var lib = loadPdfJs();
    lib.catch(function () {});
    return pickFile().then(function (file) {
      if (!file) return null;
      return Promise.all([lib, file.arrayBuffer()]).then(function (r) {
        return readPdf(r[0], new Uint8Array(r[1])).then(function (text) {
          return { name: file.name, text: text };
        });
      });
    });
  }

  // For grids such as attendance sheets, where the place of each mark
  // matters: resolves to { name, json } where json is a list of pages,
  // each a list of [text, x, y, width] (y counts up from the bottom).
  function pickPdfWords() {
    var lib = loadPdfJs();
    lib.catch(function () {});
    return pickFile().then(function (file) {
      if (!file) return null;
      return Promise.all([lib, file.arrayBuffer()]).then(function (r) {
        return readItems(r[0], new Uint8Array(r[1])).then(function (pages) {
          var round = function (n) { return Math.round(n * 10) / 10; };
          var out = pages.map(function (items) {
            return items.filter(function (it) { return it.str.trim() !== ''; }).map(function (it) {
              return [it.str, round(it.x), round(it.y), round(it.w)];
            });
          });
          return { name: file.name, json: JSON.stringify(out) };
        });
      });
    });
  }

  // For files on a meet (meet programs, timelines): resolves to
  // { name, type, bytes, json } where bytes is the whole file and json is
  // the positioned words (as in pickPdfWords) for a PDF, or '' for a
  // picture.
  function pickMeetFile() {
    var lib = loadPdfJs();
    lib.catch(function () {});
    return pickFile('application/pdf,.pdf,image/png,image/jpeg,.png,.jpg,.jpeg').then(function (file) {
      if (!file) return null;
      return file.arrayBuffer().then(function (buf) {
        var bytes = new Uint8Array(buf);
        var isPdf = /pdf$/i.test(file.type) || /\.pdf$/i.test(file.name);
        if (!isPdf) return { name: file.name, type: file.type || 'image/png', bytes: bytes, json: '' };
        return lib.then(function (pdfjsLib) {
          // pdf.js may take over the buffer it reads, so give it a copy.
          return readItems(pdfjsLib, bytes.slice()).then(function (pages) {
            var round = function (n) { return Math.round(n * 10) / 10; };
            var out = pages.map(function (items) {
              return items.filter(function (it) { return it.str.trim() !== ''; }).map(function (it) {
                return [it.str, round(it.x), round(it.y), round(it.w)];
              });
            });
            return { name: file.name, type: 'application/pdf', bytes: bytes, json: JSON.stringify(out) };
          });
        });
      });
    });
  }

  if (typeof window !== 'undefined') {
    window.swimbasePickMeetFile = pickMeetFile;
    window.swimbasePickPdfText = pickPdfText;
    window.swimbasePickPdfWords = pickPdfWords;
  }
  if (typeof module !== 'undefined') {
    module.exports = { readPdf: readPdf, readItems: readItems, textFromPages: textFromPages };
  }
})();
