"""Browser smoke test against a real Mihomo; requires Playwright and Chromium."""

import json
import os
import secrets
import socket
import subprocess
import time
from contextlib import contextmanager
from http.client import HTTPConnection
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event, Thread

try:
    from playwright.sync_api import expect, sync_playwright  # pyright: ignore[reportMissingImports]
except ImportError as error:
    raise SystemExit('Install Playwright in the smoke test environment (see README.md).') from error

ROOT = Path(__file__).resolve().parents[1]
SECRET = f'{secrets.token_hex(12)}+'
READY = Event()
RELEASE = Event()


class FixtureHost(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT / 'build', **kwargs)

    def do_GET(self):
        if self.path not in ('/ping', '/hold', '/nodes.yaml', '/rules.yaml'):
            return super().do_GET()
        if self.path == '/hold':
            READY.set()
            RELEASE.wait(20)
        if self.path == '/nodes.yaml':
            body = b'proxies: [{name: "Provider node", type: http, server: 127.0.0.1, port: 1}]'
        elif self.path == '/rules.yaml':
            body = b"payload:\n  - '+.provider.test'\n"
        else:
            body = b''
        self.send_response(200 if body else 204)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    def log_message(self, format, *args):
        pass


def free_port():
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        return sock.getsockname()[1]


@contextmanager
def core(directory, log):
    binary = os.environ.get('MIHOMO', 'mihomo')
    process = subprocess.Popen([binary, '-d', directory], stdout=log, stderr=log)
    try:
        yield
    finally:
        process.terminate()
        process.wait(timeout=10)


def await_ui(port):
    for _ in range(100):
        conn = HTTPConnection('127.0.0.1', port, timeout=1)
        try:
            conn.request('GET', '/ui/')
            response = conn.getresponse()
            if response.status == 200 and b'<base href="./">' in response.read():
                return
        except OSError:
            pass
        finally:
            conn.close()
        time.sleep(0.15)
    raise RuntimeError('Mihomo did not serve the release ZIP under /ui/')


def semantics(page):
    page.locator('flt-semantics-placeholder').evaluate('(element) => element.click()')


def test(directory, site, log):
    port, proxy_port = free_port(), free_port()
    base = f'http://127.0.0.1:{port}'
    fixture = f'http://127.0.0.1:{site.server_port}'
    Path(directory, 'config.yaml').write_text(f'''external-controller: 127.0.0.1:{port}
external-controller-cors:
  allow-origins: ["{fixture}"]
  allow-private-network: true
external-ui: ./ui
external-ui-url: {fixture}/dist.zip
mixed-port: {proxy_port}
secret: "{SECRET}"
mode: rule
log-level: info
proxy-providers:
  smoke-nodes:
    type: http
    url: {fixture}/nodes.yaml
    interval: 3600
    path: ./nodes.yaml
rule-providers:
  smoke-rules:
    type: http
    behavior: domain
    url: {fixture}/rules.yaml
    interval: 3600
    path: ./rules.yaml
proxy-groups:
  - name: 测试策略组
    type: select
    proxies: [DIRECT, REJECT]
  - name: 订阅策略组
    type: select
    use: [smoke-nodes]
rules:
  - RULE-SET,smoke-rules,测试策略组
  - DOMAIN,example.test,测试策略组
  - MATCH,DIRECT
''')

    def api(path):
        conn = HTTPConnection('127.0.0.1', port, timeout=4)
        try:
            conn.request('GET', f'/{path}', headers={'Authorization': f'Bearer {SECRET}'})
            response = conn.getresponse()
            if response.status != 200:
                raise RuntimeError(f'GET /{path} returned {response.status}')
            return json.loads(response.read())
        except (ValueError, OSError) as error:
            raise RuntimeError(f'Could not read /{path} from Mihomo') from error
        finally:
            conn.close()

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=os.environ.get('CHROMIUM'))
        page = browser.new_page(viewport={'width': 1200, 'height': 850})
        page.set_default_timeout(8000)
        errors = []
        unexpected_hosts = []
        font_cdn = 'https://fonts.gstatic.com/s/'
        # A server streaming without a reader may take a while to acknowledge
        # CLOSE. Check the browser socket state, not the peer's FIN timing.
        page.add_init_script('''window.testSockets = new Set();
          window.WebSocket = class extends WebSocket {
            constructor(...args) { super(...args); window.testSockets.add(this);
              this.addEventListener('close', () => window.testSockets.delete(this)); }
          };''')
        downloaded_fonts = set()
        page.on('response', lambda r: downloaded_fonts.add(r.url) if r.ok and r.url.startswith(font_cdn) else None)

        def route_request(route):
            if route.request.url.startswith((f'{base}/', f'{fixture}/', font_cdn)):
                return route.continue_()
            unexpected_hosts.append(route.request.url)
            return route.abort()

        page.route('**/*', route_request)
        page.on('pageerror', lambda error: errors.append(str(error)))
        page.on('console', lambda message: errors.append(message.text)
                if (message.type == 'error' and 'Failed to load resource' not in message.text)
                or 'Failed to parse font' in message.text or 'Failed to load font' in message.text else None)

        def button(name, **kwargs):
            return page.get_by_role('button', name=name, **kwargs)

        def nav(name):
            button(name, exact=True).click()

        def mutation(method, path, action, expected_status=None):
            with page.expect_response(lambda response: response.request.method == method and response.url.startswith(f'{base}/{path}')) as received:
                action()
            response = received.value
            success = response.ok if expected_status is None else response.status == expected_status
            assert success, f'{method} {path} returned {response.status}'

        with core(directory, log):
            await_ui(port)
            page.goto(f'{base}/ui/')
            semantics(page)
            expect(button('未连接', exact=True)).to_be_visible()
            button('未连接', exact=True).click()
            secret_field = page.get_by_label('Secret', exact=True)
            secret_field.click()
            # Clicking Flutter's semantics input moves focus to its editable input.
            focused = page.locator('input[aria-label="Secret"]:focus')
            focused.press_sequentially(SECRET, delay=15)
            expect(focused).to_have_value(SECRET)
            button('保存并连接', exact=True).click()
            expect(button('已连接', exact=True)).to_be_visible()
            assert page.title() == 'FlDash'
            # Exercise DOM visibility events without relying on headless window focus.
            page.evaluate("Object.defineProperty(document, 'hidden', {configurable:true, value:true}); document.dispatchEvent(new Event('visibilitychange'))")
            expect(button('等待实时数据', exact=True)).to_be_visible()
            page.wait_for_function('Array.from(window.testSockets).every(s => s.readyState >= WebSocket.CLOSING)')
            page.evaluate("delete document.hidden; document.dispatchEvent(new Event('visibilitychange'))")
            expect(button('已连接', exact=True)).to_be_visible()
            mutation('PATCH', 'configs', button('直连模式', exact=True).click)
            assert api('configs')['mode'] == 'direct'
            mutation('PATCH', 'configs', button('规则模式', exact=True).click)
            page.screenshot(path=ROOT / 'build/dashboard-desktop.png')
            # Confirm persistence and exercise the mobile navigation.
            page.reload()
            semantics(page)
            page.set_viewport_size({'width': 375, 'height': 800})
            expect(button('已连接', exact=True)).to_be_visible()
            page.screenshot(path=ROOT / 'build/dashboard-mobile.png', full_page=True)
            def view(current, target):
                button(current, exact=True).click()
                button(target, exact=True).or_(page.get_by_role('checkbox', name=target, exact=True)).click()

            nav('规则')
            expect(page.locator('flt-semantics-host')).to_contain_text('example.test')
            view('规则', 'Rule Provider')
            mutation('PUT', 'providers/rules/smoke-rules', button('更新 smoke-rules').click)
            page.set_viewport_size({'width': 1200, 'height': 850})
            nav('设置')
            try:
                version = json.loads((ROOT / 'build/web/version.json').read_text())['version']
            except (OSError, ValueError, KeyError) as error:
                raise RuntimeError('Missing build version; run scripts/build-web.sh first') from error
            expect(page.locator('flt-semantics-host')).to_contain_text(version)
            button('更新 UI').click()
            button('取消', exact=True).click()
            button('更新 UI').click()
            mutation('POST', 'upgrade/ui', button('确认更新', exact=True).click)
            expect(button('刷新页面', exact=True)).to_be_visible()
            button('添加 Controller').click()
            page.get_by_label('名称', exact=True).fill('备用后端')
            page.get_by_label('Controller 地址', exact=True).fill(base)
            button('保存并连接', exact=True).click()
            expect(button('未连接', exact=True)).to_be_visible()
            button('切换后端').click()
            button('当前 Mihomo').or_(page.get_by_role('menuitem', name='当前 Mihomo')).first.click()
            expect(button('已连接', exact=True)).to_be_visible()
            page.reload()
            semantics(page)
            expect(button('已连接', exact=True)).to_be_visible()
            page.set_viewport_size({'width': 1200, 'height': 1700})
            nav('设置')
            page.get_by_role('checkbox', name='2 秒', exact=True).click()
            button('延迟测试 URL').click()
            page.get_by_role('textbox').fill(f'{fixture}/ping')
            button('保存', exact=True).click()
            mutation('PATCH', 'configs', page.get_by_role('switch', name='IPv6').click)
            assert api('configs')['ipv6'] is False
            button('代理监听端口').click()
            button('HTTP 端口').click()
            page.get_by_label('监听端口', exact=True).click()
            page.keyboard.press('Control+a')
            page.keyboard.type('65536', delay=15)
            expect(button('应用', exact=True)).to_be_disabled()
            http_port = free_port()
            page.get_by_label('监听端口', exact=True).fill(str(http_port))
            mutation('PATCH', 'configs', button('应用', exact=True).click)
            assert api('configs')['port'] == http_port
            page.set_viewport_size({'width': 1200, 'height': 850})
            nav('代理')

            expect(button('策略组', exact=True)).to_be_visible()
            expect(page.get_by_role('textbox', name='搜索组、节点或提供者（空格分词）')).to_have_count(0)
            expect(page.get_by_role('tablist')).to_have_count(0)
            expect(button('DIRECT DIRECT Direct')).to_have_count(0)
            expect(button('测试策略组，DIRECT，Selector')).to_be_visible()
            button('搜索代理').click()
            search = page.get_by_role('textbox', name='搜索组、节点或提供者（空格分词）').last
            search.click()
            page.keyboard.type('not-a-node provider', delay=20)
            expect(button('Provider node Provider node Http')).to_be_visible()
            expect(button('测试策略组，DIRECT，Selector')).to_have_count(0)
            view('策略组', '代理提供者')
            expect(button('更新 smoke-nodes')).to_be_visible()
            view('代理提供者', '策略组')
            button('结束搜索').click()
            expect(button('测试策略组，DIRECT，Selector')).to_be_visible()
            page.screenshot(path=ROOT / 'build/proxy-groups-light.png')
            page.emulate_media(color_scheme='dark')
            page.set_viewport_size({'width': 375, 'height': 800})
            expect(button('测试策略组，DIRECT，Selector')).to_be_visible()
            # Material theme and Prism card surfaces animate their color changes.
            page.wait_for_timeout(800)
            page.screenshot(path=ROOT / 'build/proxy-groups-mobile-dark.png')
            page.set_viewport_size({'width': 1200, 'height': 850})
            view('策略组', '节点')
            expect(button('DIRECT DIRECT Direct')).to_be_visible()
            expect(button('测试策略组 测试策略组 Selector')).to_have_count(0)
            mutation('GET', 'proxies/DIRECT/delay', button('DIRECT DIRECT Direct').click)
            view('节点', '策略组')
            group_header = button('测试策略组，DIRECT，Selector')
            header_before = group_header.bounding_box()
            expect(button('整组测速', exact=True)).to_have_count(0)
            group_header.click()
            group_test = button('整组测速', exact=True)
            expect(group_test).to_be_visible()
            header_after = group_header.bounding_box()
            assert header_before['x'] == header_after['x'] and header_before['width'] == header_after['width']
            assert group_test.bounding_box()['y'] >= header_after['y'] + header_after['height']
            page.mouse.move(0, 0)
            page.wait_for_timeout(800)  # let the pointer tooltip fade before capturing the layout
            expect(page.get_by_role('textbox', name='搜索组内成员')).to_have_count(0)
            expect(button('全部协议')).to_have_count(0)
            expect(button('排序：默认')).to_have_count(0)
            page.screenshot(path=ROOT / 'build/proxy-group-expanded.png')
            mutation('PUT', 'proxies/', button('REJECT REJECT Reject').click)
            assert api('proxies')['proxies']['测试策略组']['now'] == 'REJECT'
            with page.expect_request(lambda r: '/group/' in r.url and 'timeout=2000' in r.url):
                mutation('GET', 'group/', group_test.click)
            button('测试策略组，REJECT，Selector').click()
            expect(button('REJECT REJECT Reject')).to_have_count(0)
            button('订阅策略组，Provider node，Selector').click()
            mutation('GET', 'providers/proxies/smoke-nodes/Provider%20node/healthcheck',
                     lambda: button('Provider node Provider node Http').get_by_role('button', name='测速').click(),
                     expected_status=503)
            view('策略组', '代理提供者')
            expect(button('更新 smoke-nodes')).to_be_visible()
            expect(button('测试策略组，REJECT，Selector')).to_have_count(0)
            mutation('PUT', 'providers/proxies/smoke-nodes', button('更新 smoke-nodes').click)

            nav('日志')
            button('暂停日志').click()
            button('恢复日志').click()
            nav('连接')
            button('排序：默认').click()
            button('下载速度', exact=True).or_(page.get_by_role('menuitemcheckbox', name='下载速度')).or_(page.get_by_role('menuitem', name='下载速度')).click()
            expect(button('排序：下载速度')).to_be_visible()
            # Keep one real request open through the local proxy so the UI can close it.
            with socket.create_connection(('127.0.0.1', proxy_port), timeout=5) as client:
                client.sendall(f'GET {fixture}/hold HTTP/1.1\r\nHost: 127.0.0.1:{site.server_port}\r\n\r\n'.encode())
                assert READY.wait(5), 'Proxy request did not reach the fixture'
                expect(button('关闭连接 127.0.0.1:')).to_be_visible()
                button('搜索连接').click()
                page.get_by_role('textbox', name='搜索域名、IP、规则或链路').click()
                page.keyboard.type('127.0.0.1', delay=20)
                button('关闭匹配', exact=True).click()
                expect(button('取消', exact=True)).to_be_visible()
                mutation('DELETE', 'connections/', button('关闭匹配', exact=True).last.click)
                expect(button('关闭匹配', exact=True)).to_be_disabled()
                RELEASE.set()

            # The same app also runs on an independent origin and uses real CORS.
            other = browser.new_page()
            other.add_init_script(f'''localStorage.setItem('fldash.controllers', JSON.stringify({{
                entries: [{{name:'Smoke Core', address:{json.dumps(base)}, secret:{json.dumps(SECRET)}}}], selected:0
            }}));''')
            other.route('**/*', route_request)
            other.goto(f'{fixture}/web/')
            semantics(other)
            expect(other.get_by_role('button', name='已连接', exact=True)).to_be_visible()
            other.close()

        expect(button('等待实时数据', exact=True)).to_be_visible()
        with core(directory, log):
            expect(button('已连接', exact=True)).to_be_visible(timeout=20000)
        browser.close()
        assert any('/roboto/' in url for url in downloaded_fonts), 'Roboto was not downloaded from the font CDN'
        assert any('/noto' in url for url in downloaded_fonts), 'No Noto fallback downloaded for CJK text'
        assert not errors, errors
        assert not unexpected_hosts, unexpected_hosts


if __name__ == '__main__':
    assert (ROOT / 'build/dist.zip').is_file(), 'Run scripts/build-web.sh first'
    with TemporaryDirectory() as directory, ThreadingHTTPServer(('127.0.0.1', 0), FixtureHost) as host:
        Thread(target=host.serve_forever, daemon=True).start()
        logfile = ROOT / 'build/mihomo-smoke.log'
        try:
            with logfile.open('w') as log:
                test(directory, host, log)
        finally:
            RELEASE.set()
            host.shutdown()
    print('PASS: Mihomo /ui/ release, CDN fonts, real REST mutations, WebSocket reconnect, remote CORS')
