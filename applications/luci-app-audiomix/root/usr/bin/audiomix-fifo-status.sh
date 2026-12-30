#!/bin/sh
# Show Snapcast FIFO path and live buffer usage for audiomix output tab.
fifo_path="/tmp/snapfifo"
G='<span style="color:#008000;font-weight:bold;">'
E='</span>'

fifo_buffer="—"
if [ -x /usr/bin/fifo-usage ]; then
	set -- $(/usr/bin/fifo-usage "$fifo_path" 2>/dev/null)
	if [ -n "$2" ] && [ "$2" -gt 0 ] 2>/dev/null; then
		pct=$(( $1 * 100 / $2 ))
		fifo_buffer=$(printf '%s%s%s / %s%s%s 字节（%s%d%%%s）' "$G" "$1" "$E" "$G" "$2" "$E" "$G" "$pct" "$E")
	fi
fi

printf '<div style="line-height:1.8;">路径：%s%s%s ｜ 缓冲池：<span id="audiomix-fifo-buffer">%s</span></div>' "$G" "$fifo_path" "$E" "$fifo_buffer"
cat <<'JSEOF'
<script>
(function() {
  if (window.__audiomixFifoTimer) clearInterval(window.__audiomixFifoTimer);
  function refresh() {
    fetch('/cgi-bin/luci/admin/multimedia/audiomix/fifo_usage?_=' + Date.now(), { cache: 'no-store' })
      .then(function(r) { return r.json(); })
      .then(function(d) {
        var el = document.getElementById('audiomix-fifo-buffer');
        if (!el || !d || !d.cap) return;
        var pct = Math.round((d.used || 0) * 100 / d.cap);
        el.innerHTML = '<span style="color:#008000;font-weight:bold;">' + (d.used || 0) +
          '</span> / <span style="color:#008000;font-weight:bold;">' + d.cap +
          '</span> 字节（<span style="color:#008000;font-weight:bold;">' + pct + '%</span>）';
      }).catch(function() {});
  }
  refresh();
  window.__audiomixFifoTimer = setInterval(refresh, 1000);
})();
</script>
JSEOF
