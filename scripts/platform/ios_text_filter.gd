extends RefCounted
## Masks offensive words in chat and usernames on the iPhone. App Review guideline 1.2 asks
## for a filter wherever players read each other's text. It also covers what arrives, because
## chat and rankings are shared with the Android and browser versions.

## Masked only as whole words, so ordinary words that contain one stay readable.
const WHOLE_WORDS := [
	"asshole", "assholes", "bastard", "bastards", "beaner", "beaners", "bitch", "bitches", "blowjob", "bullshit",
	"chink", "chinks", "coon", "coons", "cum", "cumming", "cunt", "cunts", "dick", "dicks", "dildo", "dyke", "dykes",
	"fag", "fags", "gook", "gooks", "handjob", "hitler", "jizz", "kike", "kikes", "kys", "molest", "molester", "nazi", "nazis",
	"nude", "nudes", "paki", "pakis", "pedo", "pedophile", "pedos", "penis", "porn", "porno", "pussy", "raghead", "rape",
	"raped", "raping", "rapist", "retard", "retarded", "retards", "shit", "shits", "shitty", "slut", "sluts", "spic", "spics",
	"towelhead", "trannies", "tranny", "vagina", "wetback", "wetbacks", "whore", "whores"
]
## Masked anywhere, even inside a longer name.
const FRAGMENTS := ["faggot", "fuck", "kill yourself", "nigga", "nigger"]

static var pattern: RegEx

static func masked(text: String) -> String:
	if pattern == null:
		pattern = RegEx.create_from_string("(?i)(?<![a-z])(?:%s)(?![a-z])|%s" % ["|".join(WHOLE_WORDS), "|".join(FRAGMENTS)])
	var result := text
	for hit in pattern.search_all(text):
		var length := hit.get_end() - hit.get_start()
		result = result.left(hit.get_start()) + "*".repeat(length) + result.substr(hit.get_end())
	return result
