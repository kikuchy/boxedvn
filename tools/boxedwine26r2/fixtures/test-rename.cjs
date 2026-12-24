const {chromium} = require('playwright');

async function test() {
    const browser = await chromium.launch({
        executablePath: process.env.CHROMIUM_PATH || undefined,
        args: ['--no-sandbox', '--disable-dev-shm-usage']
    });
    try {
        const page = await browser.newPage();
        const result = page.waitForEvent('console', {
            predicate: message => /BVNSYMLINK (PASS|FAIL)/.test(message.text()),
            timeout: 20_000
        });
        const url = new URL(process.env.BOXEDWINE_TEST_PLAYER);
        url.search = new URLSearchParams({
            root: 'root.zip', rootBase: '../data/', p: '/tmp/probe', linux: 'true',
            auto: 'true', rootfs: 'memory', storage: 'memory', sound: 'false', network: 'false'
        });
        await page.goto(url.href);
        const message = (await result).text();
        if (!message.includes('BVNSYMLINK PASS')) throw Error(message);
        console.log(message);
    } finally {
        await browser.close();
    }
}
test().catch(error => { console.error(error); process.exitCode = 1; });
