import { $ } from "bun";

/**
 * Triggers an OTA rollback workflow or moves GitHub's Latest APK release back to a prior version.
 *
 * Usage:
 *   bun run rollback:ota [previous|embedded|ota-<tag>] [--fingerprint <fp>] [--dry-run]
 *   bun run rollback:apk [v<version>] [--dry-run]
 */

interface GithubRelease {
	tagName: string;
	isLatest: boolean;
	isDraft: boolean;
	isPrerelease: boolean;
	createdAt: string;
}

const APK_TAG_RE = /^v\d+\.\d+\.\d+$/;

const usage = () => {
	console.error(
		[
			"Usage:",
			"  bun run rollback:ota [previous|embedded|ota-<tag>] [--fingerprint <fp>] [--dry-run]",
			"  bun run rollback:apk [v<version>] [--dry-run]",
		].join("\n"),
	);
	process.exit(1);
};

const requireGh = async () => {
	const check = await $`gh auth status`.quiet().nothrow();
	if (check.exitCode !== 0) {
		throw new Error("GitHub CLI is not authenticated. Run `gh auth login` first.");
	}
};

const parseFlags = (rawArgs: string[]) => {
	let dryRun = false;
	let fingerprint: string | undefined;
	const positional: string[] = [];

	for (let i = 0; i < rawArgs.length; i += 1) {
		const arg = rawArgs[i];
		if (!arg) continue;
		if (arg === "--dry-run") {
			dryRun = true;
		} else if (arg === "--fingerprint") {
			const next = rawArgs[i + 1];
			if (!next || next.startsWith("--")) {
				throw new Error("Missing value for --fingerprint");
			}
			fingerprint = next;
			i += 1;
		} else if (arg === "--help" || arg === "-h") {
			usage();
		} else if (arg.startsWith("--")) {
			throw new Error(`Unknown flag: ${arg}`);
		} else {
			positional.push(arg);
		}
	}

	return { dryRun, fingerprint, positional };
};

const rollbackOta = async (rawArgs: string[]) => {
	const { dryRun, fingerprint, positional } = parseFlags(rawArgs);
	if (positional.length > 1) usage();

	const spec = positional[0] ?? "previous";
	const ghArgs = ["workflow", "run", "rollback-ota.yml", "--ref", "main"];

	if (spec === "previous" || spec === "embedded") {
		ghArgs.push("-f", `target=${spec}`);
	} else if (spec.startsWith("ota-") && !spec.startsWith("ota-rv-")) {
		ghArgs.push("-f", "target=tag", "-f", `tag=${spec}`);
	} else {
		throw new Error(
			`Invalid OTA target "${spec}". Use previous, embedded, or an ota-* release tag.`,
		);
	}

	if (fingerprint) {
		ghArgs.push("-f", `fingerprint=${fingerprint}`);
	}

	if (dryRun) {
		console.log(`[dry-run] gh ${ghArgs.join(" ")}`);
		return;
	}

	await requireGh();
	await $`gh ${ghArgs}`;
	console.log(
		`\nTriggered rollback-ota.yml on main (${spec}). Watch it with:\n  gh run list --workflow rollback-ota.yml --limit 1`,
	);
};

const compareApkReleasesDesc = (a: GithubRelease, b: GithubRelease) =>
	Bun.semver.order(b.tagName.slice(1), a.tagName.slice(1)) ||
	b.createdAt.localeCompare(a.createdAt);

const rollbackApk = async (rawArgs: string[]) => {
	const { dryRun, positional } = parseFlags(rawArgs);
	if (positional.length > 1) usage();

	const requestedTag = positional[0];
	if (requestedTag && !APK_TAG_RE.test(requestedTag)) {
		throw new Error(
			`Invalid APK tag "${requestedTag}". Expected a version tag like v1.2.1.`,
		);
	}

	await requireGh();
	const releases =
		(await $`gh release list --limit 50 --json tagName,isLatest,isDraft,isPrerelease,createdAt`.json()) as GithubRelease[];

	const apkReleases = releases
		.filter((r) => !r.isDraft && !r.isPrerelease && APK_TAG_RE.test(r.tagName))
		.sort(compareApkReleasesDesc);

	if (apkReleases.length === 0) {
		throw new Error("No published APK releases (vX.Y.Z) found on GitHub.");
	}

	const current = apkReleases.find((r) => r.isLatest) ?? apkReleases[0]!;
	let target: GithubRelease | undefined;

	if (requestedTag) {
		target = apkReleases.find((r) => r.tagName === requestedTag);
		if (!target) {
			throw new Error(`APK release ${requestedTag} was not found on GitHub.`);
		}
		if (target.isLatest) {
			throw new Error(`${requestedTag} is already marked as Latest.`);
		}
	} else {
		const currentIndex = apkReleases.findIndex((r) => r.tagName === current.tagName);
		target = apkReleases[currentIndex + 1];
		if (!target) {
			throw new Error(`No earlier APK release exists before ${current.tagName}.`);
		}
	}

	if (dryRun) {
		console.log(
			`[dry-run] Would switch Latest APK release: ${current.tagName} -> ${target.tagName}`,
		);
		console.log(`[dry-run] gh release edit ${target.tagName} --latest`);
		return;
	}

	await $`gh release edit ${target.tagName} --latest`;
	console.log(`Moved Latest APK release from ${current.tagName} to ${target.tagName}.`);
	console.log(
		"\nNew installs now get " +
			target.tagName +
			". Devices already on " +
			current.tagName +
			" cannot downgrade on Android:",
	);
	console.log("  1. git revert <bad-commit> on dev and merge dev -> main");
	console.log("  2. gh workflow run release.yml --ref main -f kind=apk");
};

const [mode, ...rest] = process.argv.slice(2);
if (mode === "ota") {
	await rollbackOta(rest);
} else if (mode === "apk") {
	await rollbackApk(rest);
} else {
	usage();
}
