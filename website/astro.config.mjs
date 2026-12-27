// @ts-check
import { defineConfig } from 'astro/config';

export default defineConfig({
	site: 'https://yearsago.org',
	trailingSlash: 'ignore',
	build: { format: 'directory' },
});
