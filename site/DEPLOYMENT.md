# Block The Junk website release

Create or reuse the project site through DelfinIQ’s Add a site workflow. Enter **Block The Junk** as the site name and let DelfinIQ choose the hosting server. The workflow can attach **blockthejunk.com** once it is registered and verified on connected DNS. Otherwise, use the staging hostname selected by DelfinIQ on **site-kings.com**. With that connected zone and site name, the expected staging hostname is **block-the-junk.site-kings.com**.

Publish the static payload from commit 2e5c210 to the site's verified document root. The payload consists of index.html, directory.html, directory.js, privacy.html, style.css and assets/. Apply the response headers from _headers via the provider. On staging, set X-Robots-Tag to noindex and set the absolute og:image URL in the staged copy of index.html to the staging host. Keep the website’s private-testing copy until the public App Store release. Enable HTTPS and verify the certificate for the hosted name. A www-to-apex redirect is applicable once the final domain is bound.

Verify HTTP 200 for the landing page, directory, privacy policy and assets. Open the directory and search a three-digit US prefix to confirm the browser can reach junk.sitekings.net from the site's exact HTTPS origin. An empty search result is valid. The staging origin must be enabled by the public directory endpoint before publication. Confirm other staging sites are outside that origin list.

The iOS community API remains at junk.sitekings.net. The new website is its own deployment. Never copy the API database, source environment, secrets or private branding intermediates to the web root.
