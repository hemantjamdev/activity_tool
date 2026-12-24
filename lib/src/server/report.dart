import 'dart:convert';

/// Builds the HTML page for one day of activity lines.
String buildActivityReport(
  String day,
  String logPath,
  List<String> lines,
  String title,
) {
  final heading = _escape(title);
  final events = <_Event>[];
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final parts = line.split('\t');
    if (parts.length < 4) continue;
    final kind = switch (parts[2]) {
      'TAP' || 'API' || 'ERROR' || 'SCREEN' => parts[2],
      _ => 'SCREEN',
    };
    events.add(
      _Event(
        time: parts[0],
        screen: parts[1],
        kind: kind,
        summary: parts[3],
        detail: parts.length > 4 ? parts.sublist(4).join('\t') : '',
      ),
    );
  }

  final sessions = _sessions(events);
  final ordered = sessions.reversed.toList();
  final body = ordered.isEmpty
      ? '<p class="empty">Nothing has been recorded yet today.</p>'
      : ordered
            .asMap()
            .entries
            .map(
              (entry) => _sessionCard(
                entry.value.number,
                entry.value.events,
                latest: entry.key == 0,
              ),
            )
            .join();
  return '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$heading activity $day</title>
<style>
  :root { color-scheme: light; }
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; margin: 0; color: #102033; background: #eef3f7; }
  .hero { background: linear-gradient(135deg, #0b1f33 0%, #134e4a 100%); color: #fff; padding: 36px 20px 28px; }
  .hero-inner, main { max-width: 1040px; margin: 0 auto; }
  main { padding: 8px 20px 56px; }
  h1 { font-size: 30px; margin: 0 0 8px; letter-spacing: -0.03em; }
  .hero p { margin: 0; color: #d5e4e2; line-height: 1.5; }
  .path { margin-top: 10px; font-size: 13px; word-break: break-all; color: #b7ccc8; }
  .session { background: #fff; border-radius: 20px; margin-top: 18px; box-shadow: 0 10px 30px rgba(16, 32, 51, 0.06); overflow: hidden; }
  .session > summary { list-style: none; cursor: pointer; padding: 18px 22px 16px; color: inherit; }
  .session > summary::-webkit-details-marker { display: none; }
  .session-head { display: flex; justify-content: space-between; gap: 12px; align-items: flex-start; }
  .eyebrow { margin: 0; font-size: 12px; font-weight: 700; letter-spacing: 0.08em; text-transform: uppercase; color: #0f766e; display: flex; gap: 8px; align-items: center; }
  .latest { background: #ccfbf1; color: #115e59; border-radius: 999px; padding: 2px 8px; letter-spacing: 0; text-transform: none; font-size: 12px; }
  h2 { margin: 4px 0 0; font-size: 22px; letter-spacing: -0.02em; }
  .head-side { display: flex; gap: 8px; align-items: center; flex-shrink: 0; }
  .pill { background: #f2f4f7; color: #344054; border-radius: 999px; padding: 4px 10px; font-size: 12px; font-weight: 700; }
  .pill.bad { background: #fee4e2; color: #b42318; }
  .chev { width: 28px; height: 28px; border-radius: 50%; background: #f2f4f7; display: grid; place-items: center; color: #344054; transition: transform .15s ease; }
  .session[open] .chev { transform: rotate(180deg); }
  .trail { display: flex; gap: 6px; align-items: center; overflow-x: auto; margin-top: 12px; padding-bottom: 2px; }
  .session[open] > summary .trail { display: none; }
  .session-body .trail { margin-top: 0; }
  .crumb { display: inline-flex; align-items: center; gap: 6px; background: #f8fafc; border: 1px solid #eaecf0; border-radius: 999px; padding: 3px 10px 3px 3px; font-size: 13px; font-weight: 650; white-space: nowrap; }
  .crumb-arrow { color: #98a2b3; flex: none; }
  .session-body { padding: 4px 22px 22px; border-top: 1px solid #f2f4f7; }
  .flow-label { margin: 18px 0 4px; font-size: 12px; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase; color: #667085; }
  .flow-hint { margin: 0 0 12px; color: #667085; font-size: 13px; }
  .names { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; margin: 12px 0 4px; }
  .stop .when { display: block; margin-top: 2px; color: #667085; font-size: 12px; }
  .beats b { display: block; }
  .mark { width: 40px; height: 40px; border-radius: 13px; display: grid; place-items: center; }
  .mark.sm { width: 22px; height: 22px; border-radius: 7px; }
  .mark.sm svg { width: 14px; height: 14px; }
  .letter { font-weight: 800; font-size: 16px; }
  .mark.sm .letter { font-size: 11px; }
  .story { margin-top: 6px; }
  .stop { display: grid; grid-template-columns: 40px 1fr; gap: 12px; padding: 14px 0; border-top: 1px solid #f2f4f7; }
  .stop h3 { margin: 8px 0 0; font-size: 16px; }
  .beats { list-style: none; margin: 8px 0 0; padding: 0; display: grid; gap: 8px; }
  .beats li { display: flex; gap: 8px; align-items: flex-start; background: #f8fafc; border-radius: 12px; padding: 8px 10px; }
  .beats li.ERROR { background: #fef3f2; }
  .beats b { font-weight: 650; }
  .meta { display: block; color: #667085; font-size: 12px; margin-top: 2px; }
  .pass { margin: 6px 0 0; color: #98a2b3; font-size: 13px; }
  .chip { display: inline-block; padding: 2px 8px; border-radius: 999px; font-size: 12px; font-weight: 700; flex: none; margin-top: 1px; }
  .chip.SCREEN { background: #e7f0ff; color: #1849a9; } .chip.TAP { background: #e7f8ef; color: #067647; }
  .chip.API { background: #f2f4f7; color: #344054; } .chip.ERROR { background: #fee4e2; color: #b42318; }
  .fold { margin-top: 8px; }
  .fold > summary { cursor: pointer; color: #0f766e; font-size: 13px; font-weight: 600; }
  .tech { margin-top: 10px; display: grid; gap: 10px; }
  .tech p { margin: 0; }
  .label { font-size: 11px; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase; color: #667085; }
  .block { border: 1px solid #eaecf0; border-radius: 12px; overflow: hidden; background: #f8fafc; }
  .block-head { display: flex; justify-content: space-between; align-items: center; padding: 8px 10px; background: #fff; }
  .copy { border: 0; background: #0f766e; color: #fff; border-radius: 999px; padding: 4px 10px; font-size: 12px; font-weight: 700; cursor: pointer; }
  .copy.done { background: #067647; }
  .status { display: inline-block; padding: 1px 8px; border-radius: 999px; font-weight: 700; font-size: 12px; }
  .status.ok { background: #e7f8ef; color: #067647; }
  .status.bad { background: #fee4e2; color: #b42318; }
  .note { font-size: 13px; color: #667085; }
  pre { white-space: pre-wrap; word-break: break-word; margin: 0; padding: 12px; font-size: 12px; }
  .flow-row { display: flex; justify-content: space-between; align-items: center; gap: 12px; margin-top: 18px; }
  .flow-row .flow-label { margin: 0; }
  .show-viz { border: 0; background: #0f766e; color: #fff; border-radius: 999px; padding: 8px 14px; font-size: 13px; font-weight: 700; cursor: pointer; white-space: nowrap; }
  .show-viz:hover { background: #115e59; }
  .viz { border: 0; padding: 0; background: transparent; width: min(1040px, calc(100vw - 36px)); height: calc(100vh - 36px); max-height: calc(100vh - 36px); border-radius: 24px; color: #102033; }
  .viz::backdrop { background: rgba(16, 32, 51, .38); }
  .viz-sheet { height: 100%; overflow: auto; border-radius: 24px; background: #eef3f7; box-shadow: 0 24px 60px rgba(16, 32, 51, .18); }
  .viz-head { position: sticky; top: 0; z-index: 4; padding: 22px 28px 16px; background: #fff; border-bottom: 1px solid #eaecf0; }
  .viz-head::before { content: ""; position: absolute; left: 0; right: 0; top: 0; height: 6px; background: linear-gradient(90deg, #0b1f33, #0f766e 58%, #099250); }
  .viz-top { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; }
  .viz-head h2 { margin: 4px 0 0; color: #102033; font-size: 28px; letter-spacing: -.03em; }
  .viz-sub { margin: 6px 0 0; color: #667085; font-size: 13px; }
  .viz-close { border: 0; background: #0f766e; color: #fff; border-radius: 999px; padding: 8px 14px; font-weight: 700; cursor: pointer; }
  .viz-close:hover { background: #115e59; }
  .viz-meta { display: flex; justify-content: space-between; align-items: center; gap: 14px; margin-top: 14px; flex-wrap: wrap; }
  .od { display: flex; align-items: center; gap: 14px; background: #f8fafc; border: 1px solid #eaecf0; border-radius: 16px; padding: 10px 16px; }
  .od b { display: block; margin-top: 2px; font-size: 15px; }
  .od-end { text-align: right; }
  .od-line { position: relative; width: 84px; height: 18px; }
  .od-line i { position: absolute; left: 0; right: 0; top: 8px; height: 0; border-top: 2px dashed #0f766e; }
  .od-line svg { position: absolute; left: 32px; top: 0; color: #0f766e; background: #f8fafc; }
  .metrics { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 12px; }
  .metrics div { background: #f8fafc; border: 1px solid #eaecf0; border-radius: 12px; padding: 6px 10px; }
  .metrics b { font-size: 14px; }
  .metrics span { margin-left: 6px; color: #667085; font-size: 11px; font-weight: 700; letter-spacing: .04em; text-transform: uppercase; }
  .metrics .bad b { color: #b42318; }
  .replay { display: grid; grid-template-columns: minmax(0, 1fr) 320px; gap: 16px; align-items: start; padding: 6px 18px 28px; }
  .reel-wrap { display: flex; align-items: center; gap: 6px; min-width: 0; }
  .reel { display: flex; align-items: flex-start; gap: 0; overflow-x: auto; min-width: 0; padding: 14px 4px 8px; scroll-snap-type: x mandatory; }
  .step-nav { flex: none; width: 36px; height: 36px; border: 1px solid #eaecf0; background: #fff; color: #0f766e; border-radius: 50%; font-size: 20px; font-weight: 700; cursor: pointer; }
  .step-nav:focus-visible, .hop:focus-visible { outline: 2px solid #0f766e; outline-offset: 3px; }
  .hop { scroll-snap-align: center; flex: none; width: 168px; border: 0; background: transparent; color: inherit; font: inherit; text-align: center; cursor: pointer; padding: 0; }
  .join { flex: none; width: 36px; height: 2px; margin-top: 158px; background: #0f766e; position: relative; }
  .join::after { content: ""; position: absolute; right: -1px; top: -4px; border: 5px solid transparent; border-left: 6px solid #0f766e; }
  .join.back { background: #b54708; }
  .join.back::after { border-left-color: #b54708; }
  .device { display: block; width: 148px; height: 304px; margin: 0 auto; padding: 7px; border-radius: 26px; background: linear-gradient(180deg, #2a3441, #121820); box-shadow: 0 16px 28px rgba(16, 32, 51, .16); }
  .hop.on .device { box-shadow: 0 0 0 3px #fff, 0 0 0 6px #0f766e, 0 16px 28px rgba(16, 32, 51, .16); }
  .hop.trouble .device { box-shadow: 0 0 0 3px #fff, 0 0 0 6px #b42318; }
  .hop.trouble.on .device { box-shadow: 0 0 0 3px #fff, 0 0 0 6px #0f766e, 0 0 0 9px #fecaca; }
  .glass { height: 100%; border-radius: 20px; overflow: hidden; background: #fff; display: flex; flex-direction: column; position: relative; }
  .island { position: absolute; z-index: 2; top: 6px; left: 50%; width: 46px; height: 10px; margin-left: -23px; border-radius: 8px; background: #121820; }
  .face { flex: 1; min-height: 0; display: flex; flex-direction: column; color: #102033; font-size: 7px; line-height: 1.2; text-align: left; background: #fff; }
  .bar { display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; padding: 18px 8px 8px; font-size: 9px; font-weight: 700; line-height: 1.25; }
  .go { display: block; margin: 8px; height: 16px; border-radius: 6px; background: #0f766e; }
  .row { display: flex; gap: 4px; margin: 4px 8px; background: #f8fafc; border-radius: 6px; padding: 4px; }
  .row i { width: 22px; border-radius: 4px; background: #eaecf0; }
  .row span { flex: 1; display: flex; flex-direction: column; gap: 3px; justify-content: center; }
  .row span b { height: 4px; border-radius: 99px; background: #d0d5dd; }
  .row span b.t { width: 70%; background: #98a2b3; }
  .hop-kicker, .hop h3, .hop .when, .hop .blurb { display: block; }
  .hop-kicker { margin: 8px 0 0; color: #0f766e; font-size: 11px; font-weight: 800; letter-spacing: .08em; }
  .hop.back .hop-kicker { color: #b54708; }
  .hop h3 { margin: 2px 0 0; font-size: 14px; }
  .hop .when, .hop .blurb { margin: 2px 0 0; color: #667085; font-size: 11px; }
  .hop .blurb { color: #344054; min-height: 2.6em; }
  .detail { position: sticky; top: 12px; max-height: calc(100vh - 180px); overflow: auto; background: #fff; border: 1px solid #eaecf0; border-radius: 18px; padding: 16px; box-shadow: 0 10px 30px rgba(16, 32, 51, .06); }
  .detail h3 { margin: 4px 0 0; font-size: 20px; }
  .blurb { margin: 6px 0 0; color: #344054; font-size: 14px; line-height: 1.4; }
  .chips-mini { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 8px; }
  .panel[hidden] { display: none; }
  @media (max-width: 800px) {
    .replay { grid-template-columns: 1fr; }
    .reel { flex-direction: column; align-items: center; overflow-x: hidden; }
    .join { width: 2px; height: 22px; margin: 6px 0; }
    .join::after { right: auto; left: -4px; top: auto; bottom: -5px; border: 5px solid transparent; border-top: 6px solid #0f766e; border-left-color: transparent; }
    .join.back::after { border-top-color: #b54708; border-left-color: transparent; }
    .detail { position: static; max-height: none; }
  }
  @media (prefers-reduced-motion: reduce) { .reel { scroll-behavior: auto; } }
  .empty { margin-top: 24px; }
  @media (max-width: 720px) {
    .session > summary, .session-body { padding-left: 16px; padding-right: 16px; }
  }
</style>
</head>
<body>
<header class="hero"><div class="hero-inner">
<h1>$heading activity · $day</h1>
<p>${sessions.length} ${sessions.length == 1 ? 'time' : 'times'} the app was opened. Open a session to follow the screens. The same color always means the same screen.</p>
<p class="path">Plain-text copy: ${_escape(logPath)}</p>
</div></header>
<main>
$body
</main>
<script>
document.addEventListener('click', function (event) {
  var button = event.target.closest('.copy');
  if (!button) return;
  var pre = button.closest('.block').querySelector('pre');
  var text = pre ? pre.innerText : '';
  function done() {
    button.textContent = 'Copied';
    button.classList.add('done');
    setTimeout(function () {
      button.textContent = 'Copy';
      button.classList.remove('done');
    }, 1400);
  }
  if (navigator.clipboard && window.isSecureContext) {
    navigator.clipboard.writeText(text).then(done, fallback);
  } else {
    fallback();
  }
  function fallback() {
    var area = document.createElement('textarea');
    area.value = text;
    document.body.appendChild(area);
    area.select();
    document.execCommand('copy');
    area.remove();
    done();
  }
});
document.addEventListener('click', function (event) {
  var open = event.target.closest('.show-viz');
  if (open) {
    var dialog = document.getElementById(open.getAttribute('data-viz'));
    if (dialog && dialog.showModal) dialog.showModal();
    return;
  }
  if (event.target.tagName === 'DIALOG') {
    event.target.close();
    return;
  }
  var close = event.target.closest('.viz-close');
  if (close) {
    var box = close.closest('dialog');
    if (box) box.close();
    return;
  }
  var nav = event.target.closest('.step-nav');
  if (nav) {
    var replay = nav.closest('.replay');
    var hops = Array.prototype.slice.call(replay.querySelectorAll('.hop'));
    var index = hops.findIndex(function (hop) { return hop.classList.contains('on'); });
    var next = nav.classList.contains('next') ? index + 1 : index - 1;
    if (hops[next]) selectHop(hops[next]);
    return;
  }
  var hop = event.target.closest('.hop');
  if (hop) selectHop(hop);
});
document.addEventListener('keydown', function (event) {
  if (event.key !== 'ArrowRight' && event.key !== 'ArrowLeft') return;
  var dialog = document.querySelector('dialog[open]');
  if (!dialog || event.target.closest('pre, input, textarea')) return;
  var hops = Array.prototype.slice.call(dialog.querySelectorAll('.hop'));
  if (!hops.length) return;
  var index = hops.findIndex(function (hop) { return hop.classList.contains('on'); });
  var next = event.key === 'ArrowRight' ? index + 1 : index - 1;
  if (!hops[next]) return;
  event.preventDefault();
  selectHop(hops[next]);
});
function selectHop(hop) {
  var replay = hop.closest('.replay');
  replay.querySelectorAll('.hop').forEach(function (item) { item.classList.remove('on'); });
  hop.classList.add('on');
  var id = hop.getAttribute('data-panel');
  replay.querySelectorAll('.panel').forEach(function (panel) { panel.hidden = panel.id !== id; });
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  hop.scrollIntoView({ inline: 'center', block: 'nearest', behavior: reduce ? 'auto' : 'smooth' });
}
</script>
</body>
</html>
''';
}

class _Event {
  const _Event({
    required this.time,
    required this.screen,
    required this.kind,
    required this.summary,
    required this.detail,
  });

  final String time;
  final String screen;
  final String kind;
  final String summary;
  final String detail;
}

class _Session {
  const _Session({required this.number, required this.events});

  final int number;
  final List<_Event> events;
}

List<_Session> _sessions(List<_Event> events) {
  final sessions = <List<_Event>>[];
  List<_Event>? current;
  for (final event in events) {
    if (current == null || event.summary == 'App opened') {
      current = <_Event>[];
      sessions.add(current);
    }
    current.add(event);
  }
  return [
    for (var index = 0; index < sessions.length; index++)
      _Session(number: index + 1, events: sessions[index]),
  ];
}

String _sessionCard(int number, List<_Event> events, {required bool latest}) {
  final started = events.first.time;
  final ended = events.last.time;
  final stops = _stops(events);
  final problems = events.where((event) => event.kind == 'ERROR').length;
  final problemPill = problems == 0
      ? ''
      : '<span class="pill bad">$problems ${problems == 1 ? 'problem' : 'problems'}</span>';
  final badge = latest ? '<span class="latest">Latest</span>' : '';
  return '<details class="session"${latest ? ' open' : ''}>'
      '<summary>'
      '<div class="session-head">'
      '<div><p class="eyebrow">Session $number $badge</p>'
      '<h2>$started – $ended</h2></div>'
      '<div class="head-side">'
      '${_between(started, ended).isEmpty ? '' : '<span class="pill">${_between(started, ended)}</span>'}'
      '<span class="pill">${stops.length} ${stops.length == 1 ? 'screen' : 'screens'}</span>'
      '$problemPill'
      '<span class="chev" aria-hidden="true">${_svg('<path d="m6 9 6 6 6-6"/>')}</span>'
      '</div></div>'
      '${_trail(stops)}'
      '</summary>'
      '<div class="session-body">'
      '<div class="flow-row"><p class="flow-label">Where they went</p>'
      '<button type="button" class="show-viz" data-viz="viz-$number">See full journey</button></div>'
      '${_trail(stops)}'
      '<p class="flow-label">What they did there</p>'
      '${_story(stops, ended)}'
      '</div>${_journey(number, stops, started, ended)}</details>';
}

class _Stop {
  _Stop(this.screen, this.time);

  final String screen;
  final String time;
  final events = <_Event>[];
}

List<_Stop> _stops(List<_Event> events) {
  final stops = <_Stop>[];
  for (final event in events) {
    if (stops.isEmpty || stops.last.screen != event.screen) {
      stops.add(_Stop(event.screen, event.time));
    }
    stops.last.events.add(event);
  }
  return stops;
}

String _trail(List<_Stop> stops) {
  if (stops.isEmpty) return '';
  final shown = stops.length > 8 ? stops.take(7).toList() : stops;
  final extra = stops.length - shown.length;
  final pieces = <String>[];
  for (var index = 0; index < shown.length; index++) {
    if (index > 0) pieces.add('<span class="crumb-arrow">›</span>');
    final stop = shown[index];
    pieces.add(
      '<span class="crumb">${_mark(stop.screen, small: true)}${_escape(stop.screen)}</span>',
    );
  }
  if (extra > 0) {
    pieces.add('<span class="crumb-arrow">›</span>');
    pieces.add('<span class="crumb">+$extra</span>');
  }
  return '<div class="trail">${pieces.join()}</div>';
}

String _journey(int number, List<_Stop> stops, String started, String ended) {
  final events = [for (final stop in stops) ...stop.events];
  final taps = events.where((event) => event.kind == 'TAP').length;
  final loaded = events
      .where(
        (event) => event.kind == 'API' && event.summary.contains('succeeded'),
      )
      .length;
  final problems = events.where((event) => event.kind == 'ERROR').length;
  final rows = StringBuffer();
  final panels = StringBuffer();
  for (var index = 0; index < stops.length; index++) {
    final stop = stops[index];
    final back = _arrival(stop) == 'Came back';
    final trouble = stop.events.any((event) => event.kind == 'ERROR');
    final role = index == 0
        ? ' start'
        : index == stops.length - 1
        ? ' end'
        : '';
    final next = index + 1 < stops.length ? stops[index + 1].time : ended;
    final spent = _between(stop.time, next);
    final when = [
      stop.time,
      _arrival(stop),
      if (spent.isNotEmpty) spent,
    ].join(' · ');
    final panelId = 'viz-$number-stop-$index';
    final beats = stop.events
        .where((event) => !_announcesStop(event))
        .map(_beat)
        .where((beat) => beat.isNotEmpty)
        .join();
    final activity = beats.isEmpty
        ? '<p class="pass">No additional activity recorded.</p>'
        : '<ul class="beats">$beats</ul>';
    if (index > 0) {
      rows.write(
        '<span class="join${_arrival(stop) == 'Came back' ? ' back' : ''}" aria-hidden="true"></span>',
      );
    }
    rows.write(
      '<button type="button" class="hop$role${back ? ' back' : ''}${trouble ? ' trouble' : ''}${index == 0 ? ' on' : ''}" data-panel="$panelId">'
      '${_handset(stop.screen)}'
      '<span class="hop-kicker">${_stepNo(index)}${back ? ' · Back' : ''}${index == 0
          ? ' · Start'
          : index == stops.length - 1
          ? ' · End'
          : ''}</span>'
      '<h3>${_escape(stop.screen)}</h3>'
      '<span class="when">${_escape(when)}</span>'
      '<span class="blurb">${_escape(_blurb(stop))}</span>'
      '</button>',
    );
    panels.write(
      '<article class="panel" id="$panelId"${index == 0 ? '' : ' hidden'}>'
      '<p class="label">Step ${_stepNo(index)}</p>'
      '<h3>${_escape(stop.screen)}</h3>'
      '<p class="blurb">${_escape(_blurb(stop))}</p>'
      '<p class="when">${_escape(when)}</p>'
      '${_facts(stop)}'
      '$activity</article>',
    );
  }
  final from = stops.isEmpty ? '' : stops.first.screen;
  final to = stops.isEmpty ? '' : stops.last.screen;
  final duration = _between(started, ended);
  final metrics = StringBuffer()
    ..write(duration.isEmpty ? '' : _metric(duration, 'Duration'))
    ..write(
      _metric('${stops.length}', stops.length == 1 ? 'Screen' : 'Screens'),
    )
    ..write(taps == 0 ? '' : _metric('$taps', taps == 1 ? 'Action' : 'Actions'))
    ..write(loaded == 0 ? '' : _metric('$loaded', 'Loaded'))
    ..write(
      problems == 0
          ? ''
          : _metric(
              '$problems',
              problems == 1 ? 'Problem' : 'Problems',
              bad: true,
            ),
    );
  return '<dialog class="viz" id="viz-$number">'
      '<div class="viz-sheet">'
      '<header class="viz-head">'
      '<div class="viz-top"><div>'
      '<p class="eyebrow">User journey · Session $number</p>'
      '<h2>$started – $ended</h2>'
      '<p class="viz-sub">${_escape(from)} to ${_escape(to)}. These are layout sketches, not captured screens.</p>'
      '</div><button type="button" class="viz-close">Close</button></div>'
      '<div class="metrics">$metrics</div>'
      '</header>'
      '<div class="replay">'
      '<div class="reel-wrap">'
      '<button type="button" class="step-nav prev" aria-label="Previous screen">‹</button>'
      '<div class="reel">$rows</div>'
      '<button type="button" class="step-nav next" aria-label="Next screen">›</button>'
      '</div>'
      '<aside class="detail">$panels</aside></div>'
      '</div></dialog>';
}

String _metric(String value, String label, {bool bad = false}) =>
    '<div${bad ? ' class="bad"' : ''}><b>${_escape(value)}</b><span>$label</span></div>';

String _facts(_Stop stop) {
  final taps = stop.events.where((event) => event.kind == 'TAP').length;
  final loaded = stop.events
      .where(
        (event) => event.kind == 'API' && event.summary.contains('succeeded'),
      )
      .length;
  final problems = stop.events.where((event) => event.kind == 'ERROR').length;
  final bits = <String>[
    if (taps > 0)
      '<span class="pill">${taps == 1 ? '1 tap' : '$taps taps'}</span>',
    if (loaded > 0)
      '<span class="pill">${loaded == 1 ? 'Loaded' : '$loaded loaded'}</span>',
    if (problems > 0)
      '<span class="pill bad">${problems == 1 ? '1 problem' : '$problems problems'}</span>',
  ];
  if (bits.isEmpty) return '';
  return '<span class="chips-mini">${bits.join()}</span>';
}

String _blurb(_Stop stop) {
  final problem = stop.events.where((event) => event.kind == 'ERROR');
  if (problem.isNotEmpty) return _sentence(_plain(problem.first).title);
  final taps = stop.events.where((event) => event.kind == 'TAP');
  if (taps.isNotEmpty) return _sentence(taps.first.summary);
  final calls = stop.events.where((event) => event.kind == 'API');
  if (calls.isNotEmpty) {
    final title = _plain(calls.first).title;
    if (title.isNotEmpty) return _sentence(title);
  }
  return switch (_arrival(stop)) {
    'Started' => 'Opened the app.',
    'Came back' => 'Came back to ${stop.screen}.',
    'Arrived' => 'Opened ${stop.screen}.',
    _ => 'Reached ${stop.screen}.',
  };
}

String _sentence(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed.endsWith('.') ? trimmed : '$trimmed.';
}

String _between(String start, String end) {
  final from = _clockSeconds(start);
  final to = _clockSeconds(end);
  if (from == null || to == null || to <= from) return '';
  final seconds = to - from;
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  final rest = seconds % 60;
  if (minutes < 60) {
    return rest == 0 ? '${minutes}m' : '${minutes}m ${rest}s';
  }
  final hours = minutes ~/ 60;
  final minute = minutes % 60;
  return minute == 0 ? '${hours}h' : '${hours}h ${minute}m';
}

int? _clockSeconds(String time) {
  final parts = time.split(':');
  if (parts.length < 3) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  final second = int.tryParse(parts[2]);
  if (hour == null || minute == null || second == null) return null;
  return hour * 3600 + minute * 60 + second;
}

String _stepNo(int index) => (index + 1).toString().padLeft(2, '0');

String _handset(String screen) =>
    '<span class="device"><span class="glass"><span class="island"></span>'
    '${_face(screen)}</span></span>';

/// A plain phone sketch: the recorded screen name, then empty rows and a
/// button. Nothing here is taken from the app's assets or product screens.
String _face(String screen) {
  return '<span class="face">'
      '<span class="bar">${_escape(screen)}</span>'
      '<span class="row"><i></i><span><b class="t"></b><b></b></span></span>'
      '<span class="row"><i></i><span><b class="t"></b><b></b></span></span>'
      '<span class="row"><i></i><span><b></b><b></b></span></span>'
      '<i class="go"></i>'
      '</span>';
}

String _story(List<_Stop> stops, String sessionEnd) {
  final sections = StringBuffer();
  for (var index = 0; index < stops.length; index++) {
    final stop = stops[index];
    final beats = stop.events
        .where((event) => !_announcesStop(event))
        .map(_beat)
        .where((beat) => beat.isNotEmpty)
        .join();
    final body = beats.isEmpty
        ? '<p class="pass">No additional activity recorded.</p>'
        : '<ul class="beats">$beats</ul>';
    final next = index + 1 < stops.length ? stops[index + 1].time : sessionEnd;
    final spent = _between(stop.time, next);
    final when = [
      stop.time,
      _arrival(stop),
      if (spent.isNotEmpty) spent,
    ].join(' · ');
    sections.write(
      '<section class="stop">'
      '${_mark(stop.screen)}'
      '<div><h3>${_escape(stop.screen)}</h3>'
      '<span class="when">${_escape(when)}</span>'
      '$body</div></section>',
    );
  }
  return '<div class="story">$sections</div>';
}

String _arrival(_Stop stop) {
  for (final event in stop.events) {
    if (event.kind != 'SCREEN') continue;
    if (event.summary == 'App opened') return 'Started';
    if (event.summary.startsWith('Went back')) return 'Came back';
    if (event.summary.startsWith('Opened')) return 'Arrived';
  }
  return 'Here';
}

bool _announcesStop(_Event event) {
  if (event.kind != 'SCREEN') return false;
  final summary = event.summary;
  return summary == 'App opened' ||
      summary == 'Opened ${event.screen}' ||
      summary == 'Went back to ${event.screen}';
}

String _beat(_Event event) {
  final plain = _plain(event);
  final meta = plain.meta.isEmpty
      ? ''
      : '<span class="meta">${_escape(plain.meta)}</span>';
  return '<li class="${event.kind}">'
      '<span class="chip ${event.kind}">${_escape(_kindLabel(event.kind))}</span>'
      '<span><b>${_escape(plain.title)}</b>$meta${_technical(event.detail)}</span>'
      '</li>';
}

({String title, String meta}) _plain(_Event event) {
  if (event.kind == 'TAP' || event.kind == 'SCREEN') {
    return (title: event.summary, meta: '');
  }
  final parts = event.summary.split(' — ');
  final head = parts.first;
  final message = parts.length > 1 ? parts.sublist(1).join(' — ') : '';
  final match = RegExp(
    r'^(.*?) (succeeded in .+|failed(?: \(\d+\))? after .+|was cancelled after .+)$',
  ).firstMatch(head);
  final call = match?.group(1) ?? head;
  final took = match?.group(2) ?? '';
  final meta = [call, took].where((part) => part.isNotEmpty).join(' · ');
  if (head.contains('cancelled')) {
    return (title: 'Cancelled before it finished', meta: meta);
  }
  return (title: message.isEmpty ? head : message, meta: meta);
}

class _Look {
  const _Look(this.color, this.wash);

  final String color;
  final String wash;
}

_Look _look(String screen) => _palette[screen.hashCode.abs() % _palette.length];

const _palette = <_Look>[
  _Look('#175cd3', '#d1e9ff'),
  _Look('#0f766e', '#ccfbf1'),
  _Look('#b54708', '#fef0c7'),
  _Look('#6941c6', '#ebe9fe'),
  _Look('#c11574', '#fce7f6'),
  _Look('#087443', '#d3f8df'),
  _Look('#088ab2', '#cff9fe'),
  _Look('#c4320a', '#ffead5'),
];

String _mark(String screen, {bool small = false}) {
  final look = _look(screen);
  final glyph =
      '<span class="letter">${_escape(screen.isEmpty ? '?' : screen[0].toUpperCase())}</span>';
  return '<span class="mark${small ? ' sm' : ''}" style="background:${look.wash};color:${look.color}">$glyph</span>';
}

String _svg(String inner) =>
    '<svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">$inner</svg>';

String _copyBlock(String label, String text) =>
    '<div class="block"><div class="block-head"><span class="label">$label</span>'
    '<button type="button" class="copy">Copy</button></div>'
    '<pre>${_escape(text)}</pre></div>';

String _technical(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final shortened = trimmed.endsWith('…');
  final decoded = _decodeDetail(trimmed);
  if (decoded is Map) {
    return '<details class="fold"><summary>Technical details</summary>${_sections(decoded, shortened: shortened)}</details>';
  }
  final loose = _indentLoose(trimmed);
  return '<details class="fold"><summary>Technical details</summary>'
      '<div class="tech"><p class="note">This one was cut off, so it could not be split into sections.</p>'
      '${_copyBlock('Log', loose)}</div></details>';
}

Object? _decodeDetail(String raw) {
  final source = raw.endsWith('…') ? raw.substring(0, raw.length - 1) : raw;
  try {
    return jsonDecode(source);
  } catch (_) {
    try {
      return jsonDecode(_repair(source));
    } catch (_) {
      return null;
    }
  }
}

/// Closes a JSON value that was cut off mid-stream so it can be laid out.
String _repair(String raw) {
  var text = raw.trimRight();
  var inString = false;
  var escaped = false;
  final closers = <String>[];
  for (final code in text.codeUnits) {
    final char = String.fromCharCode(code);
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (char == r'\') {
        escaped = true;
      } else if (char == '"') {
        inString = false;
      }
      continue;
    }
    switch (char) {
      case '"':
        inString = true;
      case '{':
        closers.add('}');
      case '[':
        closers.add(']');
      case '}' || ']':
        if (closers.isNotEmpty) closers.removeLast();
      default:
        break;
    }
  }
  if (inString) text = '$text"';
  text = text.replaceFirst(RegExp(r',\s*$'), '');
  while (closers.isNotEmpty) {
    text += closers.removeLast();
  }
  return text;
}

String _sections(Map<dynamic, dynamic> data, {required bool shortened}) {
  final url = data['url']?.toString() ?? '';
  final status = data['status'];
  final statusCode = status is num ? status.toInt() : null;
  // Days recorded before 0.2.0 keep both under `request`.
  final request = data['request'];
  final parts = {
    'Headers': request is Map ? request['headers'] : data['headers'],
    'Payload': request is Map ? request['body'] : data['payload'],
    'Response': data['response'],
  };
  final badge = statusCode == null
      ? ''
      : '<span class="status ${statusCode >= 400 ? 'bad' : 'ok'}">$statusCode</span>';
  final note = shortened
      ? '<p class="note">This call was shortened so the page stays readable.</p>'
      : '';
  return '<div class="tech">'
      '$note'
      '${url.isEmpty ? '' : '<p><span class="label">Address</span><br>${_escape(url)}</p>'}'
      '${badge.isEmpty ? '' : '<p><span class="label">Result</span><br>$badge</p>'}'
      '${[for (final MapEntry(:key, :value) in parts.entries)
        if (value != null) _copyBlock(key, _pretty(_unwrap(value)))].join()}'
      '</div>';
}

Object? _unwrap(Object? data) {
  if (data is String) {
    final trimmed = data.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        return _unwrap(jsonDecode(trimmed));
      } catch (_) {
        return data;
      }
    }
    return data;
  }
  if (data is Map) {
    return {
      for (final entry in data.entries)
        entry.key.toString(): _unwrap(entry.value),
    };
  }
  if (data is List) return [for (final item in data) _unwrap(item)];
  return data;
}

String _pretty(Object? data) {
  if (data == null) return 'None';
  try {
    return const JsonEncoder.withIndent('  ').convert(data);
  } catch (_) {
    return data.toString();
  }
}

String _indentLoose(String raw) {
  final buffer = StringBuffer();
  var indent = 0;
  var inString = false;
  var escaped = false;
  void newline() {
    buffer.writeln();
    buffer.write('  ' * indent);
  }

  for (final code in raw.codeUnits) {
    final char = String.fromCharCode(code);
    if (inString) {
      buffer.write(char);
      if (escaped) {
        escaped = false;
      } else if (char == r'\') {
        escaped = true;
      } else if (char == '"') {
        inString = false;
      }
      continue;
    }
    switch (char) {
      case '"':
        inString = true;
        buffer.write(char);
      case '{' || '[':
        buffer.write(char);
        indent++;
        newline();
      case '}' || ']':
        indent = indent > 0 ? indent - 1 : 0;
        newline();
        buffer.write(char);
      case ',':
        buffer.write(',');
        newline();
      case ':':
        buffer.write(': ');
      case ' ' || '\n' || '\r' || '\t':
        break;
      default:
        buffer.write(char);
    }
  }
  return buffer.toString();
}

String _kindLabel(String kind) => switch (kind) {
  'TAP' => 'Tap',
  'API' => 'Server',
  'ERROR' => 'Problem',
  _ => 'Screen',
};

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
