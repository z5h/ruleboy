/* Ruleboy trace imports for the WebAssembly build.

   Plan: docs/implementation.md, "Web" and "Dump format". The generated
   code calls the rb_trace_* functions (rb_platform.h); here they rebuild
   the canonical dump block by block, exactly as platform_headless.c
   writes it, so tools/wasm_dump.mjs can compare the page's build with
   the interpreter. web_runner.html inlines this file.

   rbTrace(memory, handlers) returns the import object's `env`.
     memory()           the instance's WebAssembly.Memory (set after
                        instantiation, hence a function)
     handlers.block(b)  after each phase run: b = { step, frame, phase,
                        fires, actions, facts, errors, text }, where the
                        arrays hold lines and text is the dump block
     handlers.error(e)  each error line: e = { text, rule, phase, frame };
                        rule is "" for errors at commit
     handlers.sound(p)  rb_sound: p is the address of the tone array
     handlers.song(p)   rb_plat_song, at the end of each frame of a game
                        that uses `song`: p is the address of the song's
                        tone array, or 0 for none */

function rbTrace(memory, handlers) {
  const decoder = new TextDecoder();
  let step = 0, frame = 0, phase = "", rule = "";
  let fires = [], actions = [], facts = [], errors = [];
  let line = null;

  function cstr(p) {
    const bytes = new Uint8Array(memory().buffer);
    let end = p;
    while (bytes[end] !== 0) end++;
    return decoder.decode(bytes.subarray(p, end));
  }

  return {
    rb_trace_step(f, ph) { frame = f >>> 0; phase = cstr(ph); rule = ""; },
    rb_trace_rule(r) { rule = cstr(r); },
    rb_trace_fire(r) { fires.push("fire " + cstr(r)); },
    rb_trace_begin(kind, name) {
      const fact = kind === 102;            /* 'f' */
      line = { fact, text: (fact ? "fact " : "action ") + cstr(name) };
    },
    rb_trace_int(v) { line.text += " " + (v | 0); },
    rb_trace_name(p) { line.text += " " + cstr(p); },
    rb_trace_str(p) { line.text += " " + cstr(p); },
    rb_trace_end() { (line.fact ? facts : actions).push(line.text); line = null; },
    rb_trace_error(code, type, field) {
      let text = "error " + cstr(code);
      if (type) text += " " + cstr(type);
      if (field) text += " " + cstr(field);
      errors.push(text);
      if (handlers.error) handlers.error({ text, rule, phase, frame });
    },
    rb_trace_step_end() {
      const head = "step " + step + " frame " + frame + " phase " + phase;
      const lines = [head].concat(fires, actions, facts, errors);
      const block = { step, frame, phase, fires, actions, facts, errors,
                      text: lines.join("\n") + "\n" };
      step++;
      fires = []; actions = []; facts = []; errors = [];
      handlers.block(block);
    },
    rb_sound(p) { if (handlers.sound) handlers.sound(p); },
    rb_plat_song(p) { if (handlers.song) handlers.song(p); }
  };
}
