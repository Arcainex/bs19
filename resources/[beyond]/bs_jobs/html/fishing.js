(() => {
    const panel = document.createElement('section');
    panel.className = 'fishing-game hidden';
    panel.setAttribute('aria-label','Fishing');
    panel.innerHTML = '<header><span>FISHING <small>· CAST</small></span><b id="fishScore">0 / 3</b></header><p id="fishHint">Tap E as the marker crosses the catch zone.</p><div class="fishing-game__track"><i id="fishTarget"></i><b id="fishCursor"></b></div><div class="fishing-game__reel" hidden><label>REEL PROGRESS <b id="fishProgressValue">0%</b></label><div class="fishing-game__meter"><i id="fishProgress"></i></div><label>LINE TENSION <b id="fishTensionValue">0%</b></label><div class="fishing-game__meter fishing-game__meter--tension"><i id="fishTension"></i></div></div><footer id="fishHelp">TAP E · HOOK &nbsp; BACKSPACE · CANCEL</footer>';
    document.body.append(panel);
    const cursor = panel.querySelector('#fishCursor'), target = panel.querySelector('#fishTarget');
    const track = panel.querySelector('.fishing-game__track'), reel = panel.querySelector('.fishing-game__reel');
    window.addEventListener('message', ({data:d}) => {
        if (d.action === 'fishingOpen') {
            panel.classList.remove('hidden');
            panel.querySelector('#fishScore').textContent = '0 / 3';
            panel.querySelector('#fishHint').textContent = 'Tap E as the marker crosses the catch zone.';
            panel.querySelector('#fishHelp').textContent = 'TAP E · HOOK     BACKSPACE · CANCEL';
            panel.querySelector('header small').textContent = '· CAST';
            track.hidden = false;
            reel.hidden = true;
        }
        if (d.action === 'fishingClose') panel.classList.add('hidden');
        if (d.action === 'fishingTick') {
            const reeling = d.phase === 'reel';
            track.hidden = reeling;
            reel.hidden = !reeling;
            panel.querySelector('header small').textContent = reeling ? '· REEL' : '· CAST';
            panel.querySelector('#fishScore').textContent = reeling ? `${Math.round(d.progress*100)}%` : `${d.score} / 3`;
            if (reeling) {
                const progress = Math.max(0,Math.min(1,d.progress)), tension = Math.max(0,Math.min(1,d.tension));
                panel.querySelector('#fishProgress').style.width = `${progress*100}%`;
                panel.querySelector('#fishTension').style.width = `${tension*100}%`;
                panel.querySelector('#fishProgressValue').textContent = `${Math.round(progress*100)}%`;
                panel.querySelector('#fishTensionValue').textContent = `${Math.round(tension*100)}%`;
                panel.classList.toggle('fishing-game--danger', tension > .72);
                panel.querySelector('#fishHint').textContent = tension > .72 ? 'Release E now. The line is close to breaking.' : 'Hold E to reel. Release to ease the line.';
                panel.querySelector('#fishHelp').textContent = 'HOLD E · REEL     RELEASE · EASE     BACKSPACE · CANCEL';
            } else {
                panel.classList.remove('fishing-game--danger');
                cursor.style.left = `${Math.max(0,Math.min(1,d.cursor))*100}%`;
                target.style.left = `${(d.target-d.width/2)*100}%`;
                target.style.width = `${d.width*100}%`;
            }
        }
    });
})();
