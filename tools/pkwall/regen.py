import re, sys
p = '铁记.html'
s = open(p, encoding='utf-8').read()
m = re.search(r'\nwindow\.__PKIMG=\{', s)
assert m, 'pkimg not found'
j = s.find('};', m.start()) + 2
pkimg = s[m.start() + 1:j]
i_style = s.rfind('<style>', 0, s.find('/* ===== 吃播对战 · 动态墙'))
head = s[:i_style]
css = open('_img/pkwall.css', encoding='utf-8').read()
html = open('_img/pkwall.html', encoding='utf-8').read()
js = open('_img/pkwall.js', encoding='utf-8').read()
tail = '<style>\n' + css + '\n</style>\n' + html + '\n<script>\n' + pkimg + '\n' + js + '\n</script>\n</body>\n</html>\n'
open(p, 'w', encoding='utf-8').write(head + tail)
print('regen ok', len(head + tail))
