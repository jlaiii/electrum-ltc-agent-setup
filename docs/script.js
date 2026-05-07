/**
 * electrum-ltc-agent-setup
 * Mobile nav + terminal typewriter animation
 */

(function(){
  // ── Mobile nav toggle ──
  const toggle = document.querySelector('.menu-toggle');
  const navLinks = document.querySelector('.nav-links');
  if (toggle && navLinks) {
    toggle.addEventListener('click', () => navLinks.classList.toggle('open'));
    navLinks.querySelectorAll('a').forEach(a => {
      a.addEventListener('click', () => navLinks.classList.remove('open'));
    });
  }

  // ── Terminal typewriter ──
  const term = document.getElementById('typewriter');
  if (!term) return;

  const lines = [
    { type:'cmd',  text:'$ electrum-ltc getinfo' },
    { type:'out',  text:'{' },
    { type:'out',  text:'  "connected": true,' },
    { type:'out',  text:'  "server_height": 3103051,' },
    { type:'out',  text:'  "blockchain_height": 3103052,' },
    { type:'out',  text:'  "version": "4.3.2"' },
    { type:'out',  text:'}' },
    { type:'cmd',  text:'$ electrum-ltc getunusedaddress' },
    { type:'out',  text:'ltc1qwh4ujtuppyngm67jn9rd9mccgmzh4e7euapdhq' },
    { type:'cmd',  text:'$ electrum-ltc getbalance' },
    { type:'out',  text:'{"confirmed": "0.10382731", "unconfirmed": "0"}' },
    { type:'cmd',  text:'$ python -c "from ltc_wallet import LTCWallet; print(LTCWallet().get_unused_address())"' },
    { type:'out',  text:'ltc1qwh4ujtuppyngm67jn9rd9mccgmzh4e7euapdhq' },
    { type:'cmd',  text:'$' }
  ];

  let lineIdx = 0;
  let charIdx = 0;
  let currentLine = null;

  function startTypewriter() {
    term.innerHTML = '';
    lineIdx = 0; charIdx = 0;
    typeNext();
  }

  function typeNext() {
    if (lineIdx >= lines.length) {
      // Finished — add blinking cursor
      const cursor = document.createElement('span');
      cursor.className = 'blink';
      term.appendChild(cursor);
      setTimeout(startTypewriter, 5000);
      return;
    }

    const spec = lines[lineIdx];

    // Create new line element on first char
    if (charIdx === 0) {
      currentLine = document.createElement('div');
      currentLine.className = spec.type;
      term.appendChild(currentLine);
    }

    const full = spec.text;
    if (charIdx < full.length) {
      currentLine.textContent += full[charIdx];
      charIdx++;
      const delay = spec.type === 'cmd' ? 30 : 8;
      setTimeout(typeNext, delay);
    } else {
      // Line complete
      lineIdx++;
      charIdx = 0;
      setTimeout(typeNext, 350);
    }
  }

  // Wait for page load + brief pause
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => setTimeout(startTypewriter, 600));
  } else {
    setTimeout(startTypewriter, 600);
  }
})();
