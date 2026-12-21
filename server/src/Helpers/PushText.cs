using System.Globalization;
using System.Text;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Helpers;

/// <summary>
/// ESC-21: the push title and body of every notification type in English (<c>en</c>), Amharic
/// (<c>am</c>, Ethiopic script) and Afaan Oromoo (<c>om</c>, Latin script), rendered at send time
/// in the recipient's preferred language. Plain, respectful words for a farmer, a trucker or a
/// buyer on a small phone; the inbox renders the same type and params on the device.
///
/// Templates:
/// - <c>{token}</c> is a param rendered for reading: <c>{buyer}</c>, <c>{farmer}</c>,
///   <c>{trucker}</c> (display names), <c>{crop}</c> (the crop's local name), <c>{qty}</c>
///   (<c>500 kg</c>), <c>{amount}</c> (<c>9,640 ETB</c>, <c>9,640 ብር</c>), <c>{deadline}</c> (Ethiopia time:
///   <c>27 Oct 18:00</c> in en, on the Ethiopian clock in am and om, <c>27 ኦክቶ ከምሽቱ 12:00</c>,
///   <c>27 Onk 12:00 galgala</c>), <c>{pickup}</c> (<c>28 Oct</c>), <c>{decision}</c> (the dispute
///   verdict as a sentence), <c>{hint}</c> (what a held payout needs, from the reason code), and for
///   <c>truck_nearby</c> (LT-07) <c>{km}</c> (<c>3.2 km</c>, <c>3.2 ኪ.ሜ</c>, <c>km 3.2</c>) and
///   <c>{minutes}</c> (a whole number, never a clock time);
/// - <c>[ ... ]</c> is an optional part, dropped whole when any token in it has no value, so a
///   missing param never leaves a dangling word; a missing token outside one renders as nothing;
/// - an unknown language renders <see cref="FallbackLanguage"/>, an unknown type a generic line;
/// - FUP-286 and FUP-338: a type whose <c>reason</c> has words of its own (a judged pickup or drop-off,
///   <see cref="ReasonKeys"/>) renders those instead of the type's.
///
/// Never a phone number: names are scrubbed of digit runs before they are placed. The body is
/// capped below 140 characters.
/// </summary>
public static class PushText
{
    public static readonly IReadOnlyList<string> Languages = new[] { "en", "am", "om" };

    /// <summary>The language of a recipient whose preference is missing or unknown.</summary>
    public const string FallbackLanguage = "am";

    /// <summary>Longest body; a longer rendering (very long names) is cut with an ellipsis.</summary>
    public const int MaxBodyLength = 139;

    /// <summary>Longest title.</summary>
    public const int MaxTitleLength = 65;

    /// <summary>Longest name placed in a text; a longer one is cut with an ellipsis.</summary>
    public const int MaxNameLength = 30;

    /// <summary>East Africa Time, UTC+3 all year (no daylight saving).</summary>
    public static readonly TimeSpan EthiopiaOffset = TimeSpan.FromHours(3);

    /// <summary>A digit run this long inside a name is treated as a phone number and removed.</summary>
    private const int PhoneDigits = 7;

    private const string Ellipsis = "…";

    /// <summary>Punctuation that sits on the word before it (Latin and Ethiopic).</summary>
    private const string TightPunctuation = ".,;:!?።፣፤፥";

    /// <summary>The push title and body of <paramref name="type"/> in <paramref name="language"/>.</summary>
    public static (string Title, string Body) Render(string type, string? language, IReadOnlyDictionary<string, string> p)
    {
        var lang = LanguageOf(language);
        var templates = lang switch
        {
            "en" => En,
            "om" => Om,
            _ => Am
        };
        if (!templates.TryGetValue(type, out var template))
        {
            template = Generic[lang];
        }
        else if (type == NotificationTypes.AppealDecided)
        {
            // FUP-195: each decision has words of its own; a missing or unknown one keeps the type's neutral words.
            if (p.TryGetValue(NotificationParams.Decision, out var decided) && ByDecision(lang).TryGetValue(decided, out var byDecision))
            {
                template = byDecision;
            }
        }
        else if (p.TryGetValue(NotificationParams.Reason, out var reason)
                 && ByReason(lang).TryGetValue(ReasonKey(type, reason), out var specific))
        {
            template = specific;
        }

        return (Cap(Fill(template.Title, lang, p), MaxTitleLength), Cap(Fill(template.Body, lang, p), MaxBodyLength));
    }

    /// <summary>
    /// FUP-286 and FUP-338: the (type, reason) pairs with words of their own, as <c>type#reason</c>; every one in
    /// all three languages (parity-tested).
    /// </summary>
    public static IReadOnlyCollection<string> ReasonKeys => EnByReason.Keys;

    /// <summary>FUP-195: the decisions of <c>appeal_decided</c> with words of their own, in all three languages (parity-tested).</summary>
    public static IReadOnlyCollection<string> DecisionKeys => EnByDecision.Keys;

    private static Dictionary<string, Template> ByDecision(string language) => language switch
    {
        "en" => EnByDecision,
        "om" => OmByDecision,
        _ => AmByDecision
    };

    /// <summary>The key of a type's text for one reason: <c>type#reason</c>.</summary>
    public static string ReasonKey(string type, string reason) => type + "#" + reason;

    private static Dictionary<string, Template> ByReason(string language) => language switch
    {
        "en" => EnByReason,
        "om" => OmByReason,
        _ => AmByReason
    };

    /// <summary>The supported language of a stored preference (<c>en</c>, <c>EN</c>, <c>en-US</c>), else the fallback.</summary>
    public static string LanguageOf(string? language)
    {
        if (string.IsNullOrWhiteSpace(language))
        {
            return FallbackLanguage;
        }

        var code = language.Trim();
        var cut = code.IndexOfAny(new[] { '-', '_' });
        if (cut > 0)
        {
            code = code[..cut];
        }

        code = code.ToLowerInvariant();
        return Languages.Contains(code) ? code : FallbackLanguage;
    }

    /// <summary>
    /// An ETB amount for reading, with the unit the app shows in that language: <c>9640.00</c> is
    /// <c>9,640 ETB</c> (en), <c>9,640 ብር</c> (am), <c>9,640 Birrii</c> (om); <c>9640.5</c> keeps
    /// two decimals.
    /// </summary>
    public static string FormatAmount(string language, string? amountEtb)
    {
        if (!decimal.TryParse(amountEtb, NumberStyles.Number, CultureInfo.InvariantCulture, out var value) || value < 0)
        {
            return string.Empty;
        }

        var format = value == decimal.Truncate(value) ? "#,0" : "#,0.00";
        return value.ToString(format, CultureInfo.InvariantCulture) + " " + CurrencyUnits[Index(language)];
    }

    /// <summary>
    /// An ISO UTC time in Ethiopia time: the Gregorian day and month in the language, then the
    /// time on the clock the language reads (<see cref="FormatClock"/>): <c>27 Oct 18:00</c> (en),
    /// <c>27 ኦክቶ ከምሽቱ 12:00</c> (am), <c>27 Onk 12:00 galgala</c> (om).
    /// </summary>
    public static string FormatDeadline(string language, string? iso)
        => TryEthiopiaTime(iso, out var local)
            ? $"{FormatDay(language, local)} {FormatClock(language, local.Hour, local.Minute)}"
            : string.Empty;

    /// <summary>An ISO UTC date in Ethiopia time, day and month only: <c>28 Oct</c>.</summary>
    public static string FormatDate(string language, string? iso)
        => TryEthiopiaTime(iso, out var local) ? FormatDay(language, local) : string.Empty;

    /// <summary>
    /// LT-04: an Ethiopia wall-clock time (24-hour <paramref name="hour"/>, 0 to 23) as the
    /// language reads it. Amharic and Afaan Oromo read the Ethiopian clock, whose day starts at 6
    /// in the morning, always with the part of the day: <c>ከቀኑ 7:20</c> (am, the part first) and
    /// <c>7:20 waaree booda</c> (om, the part after). English keeps the 24-hour clock: <c>13:20</c>.
    /// Spec live-trip.md section 9. The cases in
    /// <c>specs/contracts/fixtures/ethiopian-clock-cases.json</c> are shared with the app's
    /// <c>EthiopianClock</c>, so a notification and the screen it opens read the same time.
    /// </summary>
    internal static string FormatClock(string language, int hour, int minute)
        => Index(language) == 0
            ? TwentyFourHourTime(hour, minute)
            : WithDayPart(language, hour, EthiopianTime(hour, minute));

    /// <summary>
    /// LT-04: a window between two Ethiopia wall-clock times. On the Ethiopian clock the part of
    /// the day is said once when both ends share it (<c>ከቀኑ 7:20-8:00</c>) and at each end when it
    /// changes (<c>ከቀኑ 11:30-ከምሽቱ 12:30</c>); English reads <c>13:20-14:00</c>.
    /// </summary>
    internal static string FormatClockRange(string language, int fromHour, int fromMinute, int toHour, int toMinute)
    {
        if (Index(language) == 0)
        {
            return $"{TwentyFourHourTime(fromHour, fromMinute)}-{TwentyFourHourTime(toHour, toMinute)}";
        }

        return DayPart(fromHour) == DayPart(toHour)
            ? WithDayPart(language, fromHour, $"{EthiopianTime(fromHour, fromMinute)}-{EthiopianTime(toHour, toMinute)}")
            : $"{FormatClock(language, fromHour, fromMinute)}-{FormatClock(language, toHour, toMinute)}";
    }

    // ===== rendering =====

    /// <summary>The template with its tokens placed and its optional parts kept or dropped, then tidied.</summary>
    private static string Fill(string template, string language, IReadOnlyDictionary<string, string> p)
    {
        var output = new StringBuilder(template.Length + 48);
        var start = 0;
        while (start < template.Length)
        {
            var open = template.IndexOf('[', start);
            if (open < 0)
            {
                output.Append(Substitute(template[start..], language, p, out _));
                break;
            }

            output.Append(Substitute(template[start..open], language, p, out _));
            var close = template.IndexOf(']', open + 1);
            if (close < 0)
            {
                close = template.Length;
            }

            var optional = Substitute(template[(open + 1)..close], language, p, out var complete);
            if (complete)
            {
                output.Append(optional);
            }

            start = close + 1;
        }

        return Tidy(output.ToString());
    }

    /// <summary>Places every <c>{token}</c>; <paramref name="complete"/> is false when one had no value.</summary>
    private static string Substitute(string text, string language, IReadOnlyDictionary<string, string> p, out bool complete)
    {
        complete = true;
        var output = new StringBuilder(text.Length + 32);
        var i = 0;
        while (i < text.Length)
        {
            var open = text.IndexOf('{', i);
            if (open < 0)
            {
                output.Append(text, i, text.Length - i);
                break;
            }

            output.Append(text, i, open - i);
            var close = text.IndexOf('}', open + 1);
            if (close < 0)
            {
                break; // a stray brace is dropped with the rest of the part
            }

            var value = Token(text[(open + 1)..close], language, p);
            if (value.Length == 0)
            {
                complete = false;
            }

            output.Append(value);
            i = close + 1;
        }

        return output.ToString();
    }

    private static string Token(string token, string language, IReadOnlyDictionary<string, string> p) => token switch
    {
        "buyer" => Name(Get(p, NotificationParams.BuyerName)),
        "farmer" => Name(Get(p, NotificationParams.FarmerName)),
        "trucker" => Name(Get(p, NotificationParams.TruckerName)),
        "crop" => Crop(language, Get(p, NotificationParams.CropType)),
        "qty" => Quantity(language, Get(p, NotificationParams.QuantityKg)),
        "amount" => FormatAmount(language, Get(p, NotificationParams.AmountEtb)),
        "deadline" => FormatDeadline(language, Get(p, NotificationParams.DeadlineAt)),
        "pickup" => FormatDate(language, Get(p, NotificationParams.PickupDate)),
        "decision" => Pick(Decisions, language, Get(p, NotificationParams.Resolution)),
        "hint" => Pick(PayoutHints, language, Get(p, NotificationParams.Reason)),
        "km" => Distance(language, Get(p, NotificationParams.DistanceKm)),
        "minutes" => Minutes(Get(p, NotificationParams.Minutes)),
        // Order-lifecycle 2.26.0: the agreed commission rate of order_commission_changed.
        "rate" => Percent(Get(p, NotificationParams.CommissionRate)),
        // ESC-28: reputation pushes.
        "points" => Minutes(Get(p, NotificationParams.Points)),
        "total" => Count(Get(p, NotificationParams.ActivePoints)),
        "cause" => PickOrEmpty(PenaltyCauses, language, Get(p, NotificationParams.Code)),
        "tierline" => Pick(TierLines, language, Get(p, NotificationParams.ToTier)),
        "until" => FormatDate(language, Get(p, NotificationParams.RestrictedUntil)),
        _ => string.Empty
    };

    private static string? Get(IReadOnlyDictionary<string, string> p, string key)
        => p.TryGetValue(key, out var value) ? value : null;

    /// <summary>One space between words, none before punctuation, none at the ends.</summary>
    private static string Tidy(string text)
    {
        var output = new StringBuilder(text.Length);
        foreach (var c in text)
        {
            if (char.IsWhiteSpace(c))
            {
                if (output.Length > 0 && output[^1] != ' ')
                {
                    output.Append(' ');
                }

                continue;
            }

            if (TightPunctuation.Contains(c) && output.Length > 0 && output[^1] == ' ')
            {
                output.Length--;
            }

            output.Append(c);
        }

        return output.ToString().Trim();
    }

    private static string Cap(string text, int max)
        => text.Length <= max ? text : Cut(text, max - 1) + Ellipsis;

    /// <summary>The first <paramref name="length"/> characters, one fewer when that would split a surrogate pair.</summary>
    private static string Cut(string text, int length)
    {
        if (length > 0 && char.IsHighSurrogate(text[length - 1]))
        {
            length--;
        }

        return text[..length].TrimEnd();
    }

    /// <summary>A display name as <see cref="ScrubName"/> leaves it, cut to <see cref="MaxNameLength"/>.</summary>
    internal static string Name(string? raw) => Cap(ScrubName(raw), MaxNameLength);

    /// <summary>Characters that join the parts of a written phone number.</summary>
    private const string PhoneSeparators = "+-()./_";

    /// <summary>
    /// A display name safe to show another party: all numerals and phone separators go when it holds
    /// <see cref="PhoneDigits"/> or more of them in total (however they are separated, Ethiopic
    /// numerals included), and template, control and format characters (a right-to-left override
    /// could reorder the rest of the text) go always. The inbox stores names through this too.
    /// </summary>
    public static string ScrubName(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
        {
            return string.Empty;
        }

        var dropNumbers = raw.Count(char.IsNumber) >= PhoneDigits;
        var output = new StringBuilder(raw.Length);
        foreach (var c in raw)
        {
            if (dropNumbers && (char.IsNumber(c) || PhoneSeparators.Contains(c)))
            {
                output.Append(' ');
                continue;
            }

            if (c is '{' or '}' or '[' or ']' || char.IsControl(c)
                || CharUnicodeInfo.GetUnicodeCategory(c) == UnicodeCategory.Format)
            {
                continue;
            }

            output.Append(c);
        }

        return Tidy(output.ToString());
    }

    private static string Crop(string language, string? code)
    {
        if (string.IsNullOrWhiteSpace(code))
        {
            return string.Empty;
        }

        return CropNames.TryGetValue(code.Trim().ToLowerInvariant(), out var names)
            ? names[Index(language)]
            : Name(code);
    }

    /// <summary>A quantity in kilograms with the unit the language writes: <c>500 kg</c>, <c>500 ኪ.ግ</c>, <c>kg 500</c>.</summary>
    private static string Quantity(string language, string? kg)
    {
        if (!decimal.TryParse(kg, NumberStyles.Number, CultureInfo.InvariantCulture, out var value) || value <= 0)
        {
            return string.Empty;
        }

        var number = value.ToString("#,0.##", CultureInfo.InvariantCulture);
        return language switch
        {
            "en" => number + " kg",
            "om" => "kg " + number,
            _ => number + " ኪ.ግ"
        };
    }

    /// <summary>LT-07: a distance in kilometres, one decimal, with the unit the language writes: <c>3.2 km</c>, <c>3.2 ኪ.ሜ</c>, <c>km 3.2</c>.</summary>
    private static string Distance(string language, string? km)
    {
        if (!decimal.TryParse(km, NumberStyles.Number, CultureInfo.InvariantCulture, out var value) || value < 0)
        {
            return string.Empty;
        }

        var number = value.ToString("0.0", CultureInfo.InvariantCulture);
        return language switch
        {
            "en" => number + " km",
            "om" => "km " + number,
            _ => number + " ኪ.ሜ"
        };
    }

    /// <summary>LT-07: a whole number of minutes above zero; anything else drops its optional part.</summary>
    private static string Minutes(string? minutes)
        => int.TryParse(minutes, NumberStyles.None, CultureInfo.InvariantCulture, out var value) && value > 0
            ? value.ToString(CultureInfo.InvariantCulture)
            : string.Empty;

    /// <summary>A rate fraction as a percent (<c>0.025</c> is <c>2.5%</c>, <c>0</c> is <c>0%</c>), else nothing.</summary>
    private static string Percent(string? rate)
        => decimal.TryParse(rate, NumberStyles.Number, CultureInfo.InvariantCulture, out var value) && value is >= 0m and <= 1m
            ? (value * 100m).ToString("0.##", CultureInfo.InvariantCulture) + "%"
            : string.Empty;

    /// <summary>A whole number of 0 or more (ESC-28's point total), else nothing.</summary>
    private static string Count(string? value)
        => int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var number) && number >= 0
            ? number.ToString(CultureInfo.InvariantCulture)
            : string.Empty;

    /// <summary>The phrase for <paramref name="code"/>, or nothing for an unknown code (its optional part drops).</summary>
    private static string PickOrEmpty(Dictionary<string, string[]> phrases, string language, string? code)
        => code != null && phrases.TryGetValue(code, out var byLanguage) ? byLanguage[Index(language)] : string.Empty;

    private static string Pick(Dictionary<string, string[]> sentences, string language, string? code)
        => sentences.TryGetValue(code ?? string.Empty, out var byLanguage)
            ? byLanguage[Index(language)]
            : sentences[string.Empty][Index(language)];

    private static bool TryEthiopiaTime(string? iso, out DateTime local)
    {
        local = default;
        if (string.IsNullOrWhiteSpace(iso)
            || !DateTime.TryParse(iso, CultureInfo.InvariantCulture,
                DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out var utc))
        {
            return false;
        }

        local = utc + EthiopiaOffset;
        return true;
    }

    private static string FormatDay(string language, DateTime local)
        => $"{local.Day.ToString(CultureInfo.InvariantCulture)} {Months[Index(language)][local.Month - 1]}";

    /// <summary>The 24-hour clock: <c>13:20</c>, <c>02:00</c>.</summary>
    private static string TwentyFourHourTime(int hour, int minute)
        => $"{hour.ToString("00", CultureInfo.InvariantCulture)}:{minute.ToString("00", CultureInfo.InvariantCulture)}";

    /// <summary>
    /// The Ethiopian clock without the part of the day: the hour is (h - 6) mod 12, written
    /// (h + 6) % 12 so it never goes negative, with 0 shown as 12; <c>13:20</c> is <c>7:20</c>.
    /// </summary>
    private static string EthiopianTime(int hour, int minute)
    {
        var h = (hour + 6) % 12;
        return $"{(h == 0 ? 12 : h).ToString(CultureInfo.InvariantCulture)}:{minute.ToString("00", CultureInfo.InvariantCulture)}";
    }

    /// <summary>The part of the day of a 24-hour hour: 0 night (0 to 5), 1 morning (6 to 11), 2 day (12 to 17), 3 evening (18 to 23).</summary>
    private static int DayPart(int hour) => hour / 6;

    /// <summary>The part of the day where the language says it: before the time in am, after it in om.</summary>
    private static string WithDayPart(string language, int hour, string time)
        => Index(language) == 2
            ? $"{time} {OmDayParts[DayPart(hour)]}"
            : $"{AmDayParts[DayPart(hour)]} {time}";

    /// <summary>Column of a language in the per-language arrays: en, am, om.</summary>
    private static int Index(string language) => language switch
    {
        "en" => 0,
        "om" => 2,
        _ => 1
    };

    // ===== words =====

    /// <summary>The currency word after an amount (en, am, om), as the app's price labels write it.</summary>
    private static readonly string[] CurrencyUnits = { "ETB", "ብር", "Birrii" };

    private static readonly string[][] Months =
    {
        new[] { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" },
        new[] { "ጃን", "ፌብ", "ማርች", "ኤፕሪ", "ሜይ", "ጁን", "ጁላይ", "ኦገስ", "ሴፕቴ", "ኦክቶ", "ኖቬም", "ዲሴም" },
        new[] { "Ama", "Gur", "Bit", "Elb", "Cam", "Wax", "Ado", "Hag", "Ful", "Onk", "Sad", "Mud" }
    };

    /// <summary>The parts of the day on the Ethiopian clock, by <see cref="DayPart"/>: night, morning, day, evening.</summary>
    private static readonly string[] AmDayParts = { "ከሌሊቱ", "ከጠዋቱ", "ከቀኑ", "ከምሽቱ" };

    /// <summary>The same parts in Afaan Oromoo, said after the time.</summary>
    private static readonly string[] OmDayParts = { "halkan", "ganama", "waaree booda", "galgala" };

    /// <summary>The crop codes order create accepts, as the app's own crop names (en, am, om).</summary>
    private static readonly Dictionary<string, string[]> CropNames = new(StringComparer.Ordinal)
    {
        { "teff", new[] { "teff", "ጤፍ", "xaafii" } },
        { "wheat", new[] { "wheat", "ስንዴ", "qamadii" } },
        { "barley", new[] { "barley", "ገብስ", "garbuu" } },
        { "maize", new[] { "maize", "በቆሎ", "boqqolloo" } },
        { "chickpea", new[] { "chickpeas", "ሽምብራ", "shumburaa" } },
        { "lentils", new[] { "lentils", "ምስር", "misira" } },
        { "sorghum", new[] { "sorghum", "ማሽላ", "mashilaa" } },
        { "coffee", new[] { "coffee", "ቡና", "buna" } },
        { "sesame", new[] { "sesame", "ሰሊጥ", "saliixaa" } }
    };

    /// <summary>The dispute verdict (<c>resolution</c>) as a sentence; the empty key is the fallback.</summary>
    private static readonly Dictionary<string, string[]> Decisions = new(StringComparer.Ordinal)
    {
        {
            "farmer_wins",
            new[] { "The money goes to the farmer.", "ገንዘቡ ለገበሬው ይከፈላል።", "Maallaqni qonnaan bulaaf kaffalama." }
        },
        {
            "buyer_wins",
            new[] { "The money goes back to the buyer.", "ገንዘቡ ለገዢው ይመለሳል።", "Maallaqni bitataaf deebi'a." }
        },
        {
            string.Empty,
            new[] { "Open the app for the details.", "ዝርዝሩን በመተግበሪያው ይመልከቱ።", "Bal'ina isaa appii keessatti ilaalaa." }
        }
    };

    /// <summary>
    /// ESC-28: why penalty points were added, by event code (en, am, om). am and om await native review.
    /// </summary>
    private static readonly Dictionary<string, string[]> PenaltyCauses = new(StringComparer.Ordinal)
    {
        { "DECLINED_REQUEST", new[] { "declining an order", "ትዕዛዝ ውድቅ በማድረግዎ", "ajaja diduu" } },
        { "RESPONSE_EXPIRED", new[] { "not answering an order", "ለትዕዛዝ ምላሽ ባለመስጠትዎ", "ajajaaf deebii dhabuu" } },
        { "CANCELLED_AFTER_ACCEPT", new[] { "cancelling an accepted order", "የተቀበሉትን ትዕዛዝ በመሰረዝዎ", "ajaja fudhatame haquu" } },
        { "LATE_CANCEL", new[] { "cancelling close to pickup", "ለመረከቢያ ቀን ቅርብ ሆኖ በመሰረዝዎ", "yeroo fe'umsaatti dhihaatee haquu" } },
        { "TRIP_CANCELLED_WITH_BOOKINGS", new[] { "cancelling a booked trip", "የተያዘ ጉዞ በመሰረዝዎ", "imala qabame haquu" } },
        { "NO_SHOW", new[] { "missing a pickup", "ለመረከብ ባለመገኘትዎ", "fe'umsaaf dhiyaachuu dhabuu" } },
        { "DELIVERY_OVERDUE", new[] { "a late delivery", "ማድረሻው በመዘግየቱ", "geejjiba tursiisuu" } }
    };

    /// <summary>
    /// ESC-28: what a tier change means for the party, by the new tier (en, am, om); the empty key is
    /// the fallback. am and om await native review.
    /// </summary>
    private static readonly Dictionary<string, string[]> TierLines = new(StringComparer.Ordinal)
    {
        {
            "good",
            new[]
            {
                "Your reputation is back to good.",
                "ዝናዎ ወደ ጥሩ ተመልሷል።",
                "Maqaan gaariin keessan gara gaariitti deebi'eera."
            }
        },
        {
            "warning",
            new[]
            {
                "This is a warning: more penalty points would show buyers a Low reputation label.",
                "ማስጠንቀቂያ፦ ተጨማሪ የቅጣት ነጥብ ካገኙ ገዢዎች ዝቅተኛ ዝና የሚል ምልክት ያያሉ።",
                "Akeekkachiisa: qabxiin adabbii dabalataa bitattoota mallattoo Maqaa Gadi Aanaa argisiisa."
            }
        },
        {
            "low",
            new[]
            {
                "Buyers now see a Low reputation label on your listings and trips.",
                "ገዢዎች አሁን በዝርዝሮችዎና በጉዞዎችዎ ላይ ዝቅተኛ ዝና የሚል ምልክት ያያሉ።",
                "Bitattoonni amma tarreeffamaa fi imala keessan irratti mallattoo Maqaa Gadi Aanaa argu."
            }
        },
        {
            "restricted",
            new[]
            {
                "You cannot take new orders for now. Your current orders continue.",
                "ለጊዜው አዲስ ትዕዛዝ መቀበል አይችሉም። ያሉት ትዕዛዞችዎ ይቀጥላሉ።",
                "Amma ajaja haaraa fudhachuu hin dandeessan. Ajajni keessan kan jiru itti fufa."
            }
        },
        {
            string.Empty,
            new[]
            {
                "Open My reputation to see the change.",
                "ለውጡን ለማየት የእኔ ዝና የሚለውን ይክፈቱ።",
                "Jijjiirama ilaaluuf Maqaa Gaarii Koo banaa."
            }
        }
    };

    /// <summary>What a held payout needs, by payout-block reason; the empty key is the fallback.</summary>
    private static readonly Dictionary<string, string[]> PayoutHints = new(StringComparer.Ordinal)
    {
        {
            "fayda_required",
            new[]
            {
                "Please verify your Fayda ID in the app.",
                "እባክዎ በመተግበሪያው የፋይዳ መታወቂያዎን ያረጋግጡ።",
                "Maaloo appii keessatti Fayda ID keessan mirkaneessaa."
            }
        },
        {
            "phone_unverified",
            new[]
            {
                "Please verify your phone number in the app.",
                "እባክዎ በመተግበሪያው ስልክ ቁጥርዎን ያረጋግጡ።",
                "Maaloo appii keessatti lakkoofsa bilbilaa keessan mirkaneessaa."
            }
        },
        {
            "profile_missing",
            new[]
            {
                "Please complete your profile in the app.",
                "እባክዎ በመተግበሪያው መገለጫዎን ያሟሉ።",
                "Maaloo appii keessatti odeeffannoo keessan guutaa."
            }
        },
        {
            string.Empty,
            new[]
            {
                "Open the app to see what is needed.",
                "ምን እንደሚያስፈልግ ለማየት መተግበሪያውን ይክፈቱ።",
                "Maal akka barbaachisu ilaaluuf appii banaa."
            }
        }
    };

    // ===== templates =====

    private readonly record struct Template(string Title, string Body);

    private static readonly Dictionary<string, Template> Generic = new(StringComparer.Ordinal)
    {
        { "en", new("Order update", "Open the app to see what changed.") },
        { "am", new("የትዕዛዝ መረጃ", "ምን እንደተለወጠ ለማየት መተግበሪያውን ይክፈቱ።") },
        { "om", new("Haalli ajajaa jijjiirameera", "Maal akka jijjiirame ilaaluuf appii banaa.") }
    };

    private static readonly Dictionary<string, Template> En = new(StringComparer.Ordinal)
    {
        [NotificationTypes.PaymentConfirmed] = new(
            "Payment received",
            "Your payment[ of {amount}][ for {qty} {crop}] is held safely. We will tell you when the farmer answers."),
        [NotificationTypes.OrderRequest] = new(
            "New order[: {qty} {crop}]",
            "Buyer {buyer} paid[ {amount} for you], held safely until delivery. Please accept or decline[ by {deadline}]."),
        [NotificationTypes.FarmerAccepted] = new(
            "Farmer accepted",
            "Farmer {farmer} accepted your order[ of {qty} {crop}]. We are now asking the trucker."),
        [NotificationTypes.TransportRequest] = new(
            "Transport request[: {qty} {crop}]",
            "Farmer {farmer} accepted an order on your trip. Please accept or decline[ by {deadline}]."),
        [NotificationTypes.OrderConfirmed] = new(
            "Order confirmed",
            "Everyone has agreed to the order[ of {qty} {crop}].[ Pickup: {pickup}.]"),
        [NotificationTypes.OrderRejected] = new(
            "Order declined",
            "Farmer {farmer} declined your order[ of {qty} {crop}]. Your money will be returned to you."),
        [NotificationTypes.TransportFailed] = new(
            "Transport fell through",
            "The trucker cannot carry your order[ of {qty} {crop}]. Please decide[ by {deadline}]. You can cancel for a full refund."),
        [NotificationTypes.TransportFailedKeepCrops] = new(
            "Transport fell through",
            "The trucker for the order[ of {qty} {crop}] dropped out. Please keep the crops until the buyer decides."),
        [NotificationTypes.RequestExpired] = new(
            "Request closed",
            "The request for the order[ of {qty} {crop}] closed because it was not answered in time."),
        [NotificationTypes.RequestOnHold] = new(
            "Request on hold",
            "Transport for the order[ of {qty} {crop}] is not available. The buyer is deciding, so you do not need to answer now."),
        [NotificationTypes.OrderCancelled] = new(
            "Order cancelled",
            "The order[ of {qty} {crop}] was cancelled. Any money held is returned to the buyer."),
        [NotificationTypes.OrderExpiredUnpaid] = new(
            "Order closed",
            "Your order[ of {qty} {crop}] was closed because it was not paid in time. You can place a new order."),
        [NotificationTypes.OrderCommissionChanged] = new(
            "Order total changed",
            "The platform commission on your order[ of {qty} {crop}] changed.[ It is now {rate}.][ New total: {amount}.] Nothing has been paid yet."),
        [NotificationTypes.PaymentFailed] = new(
            "Payment failed",
            "Your payment[ of {amount}] did not go through. Please try again in the app."),
        [NotificationTypes.RequestReminder] = new(
            "Reminder: your answer is needed",
            "The order[ of {qty} {crop}] is waiting for your answer.[ Please answer by {deadline}.]"),
        [NotificationTypes.PickupOverdue] = new(
            "Pickup is late",
            "Your order[ of {qty} {crop}] was not picked up on time. Open the app to see your options, including a full refund."),
        [NotificationTypes.PickupMissed] = new(
            "Pickup missed",
            "The order[ of {qty} {crop}] was not picked up on time. The buyer may now cancel it for a refund."),
        [NotificationTypes.DeliveryScheduled] = new(
            "Transport arranged",
            "Trucker {trucker} will carry the order[ of {qty} {crop}].[ Pickup: {pickup}.]"),
        [NotificationTypes.BuyerCollecting] = new(
            "Buyer is coming",
            "Buyer {buyer} will collect the order[ of {qty} {crop}] from you. Please have the crops ready."),
        [NotificationTypes.PickedUp] = new(
            "Crops picked up",
            "Your order[ of {qty} {crop}] was picked up from the farmer."),
        [NotificationTypes.HandoffRecorded] = new(
            "Handoff recorded",
            "The handoff[ of {qty} {crop}] is recorded. You are paid after the buyer receives the crops."),
        [NotificationTypes.InTransit] = new(
            "On the way",
            "Your order[ of {qty} {crop}] is on the way to you."),
        [NotificationTypes.TruckNearby] = new(
            "Truck nearby",
            "Trucker {trucker} is near you[, {km} away][, arriving in about {minutes} minutes]. Please be ready to receive the crops."),
        [NotificationTypes.Delivered] = new(
            "Order delivered",
            "Your order[ of {qty} {crop}] was delivered. If something is wrong, report it[ by {deadline}]. If not, the farmer is paid."),
        [NotificationTypes.DeliveredPayoutPending] = new(
            "Delivered, payment coming",
            "The order[ of {qty} {crop}] was delivered. Your payment is sent after the buyer's 48 hour check."),
        [NotificationTypes.OrderSettled] = new(
            "Order complete",
            "The order[ of {qty} {crop}] is complete and everyone is paid. Thank you."),
        [NotificationTypes.RefundSent] = new(
            "Refund sent",
            "Your refund[ of {amount}] has been sent to you."),
        [NotificationTypes.PayoutSent] = new(
            "Payment sent",
            "Your payment[ of {amount}] has been sent to you. Thank you."),
        [NotificationTypes.PayoutBlocked] = new(
            "Payment on hold",
            "Your payment[ of {amount}] is waiting. {hint}"),
        [NotificationTypes.PayoutProcessing] = new(
            "Payment being processed",
            "Our team is sending your payment[ of {amount}] by hand. It can take a few days."),
        [NotificationTypes.DisputeOpened] = new(
            "Problem reported",
            "A problem was reported on your order[ of {qty} {crop}]. The money stays held until our team decides."),
        [NotificationTypes.DisputeReceived] = new(
            "Report received",
            "We received your report. The money stays held until our team decides."),
        [NotificationTypes.DisputeResolved] = new(
            "Decision made",
            "Our team has decided on the reported problem. {decision}"),
        [NotificationTypes.UnderReview] = new(
            "Payment under review",
            "Our team is checking the payment for your order. We will tell you when it is done."),
        [NotificationTypes.PenaltyRecorded] = new(
            "Penalty points added",
            "Points were added[ for {cause}].[ Added: {points}.][ Total: {total}.] See My reputation to learn why or to appeal."),
        [NotificationTypes.TierChanged] = new(
            "Your reputation changed",
            "{tierline}[ You can take new orders again after {until}.]"),
        // FUP-195: the neutral words, for a decision this text does not know (EnByDecision has each decision's own).
        [NotificationTypes.AppealDecided] = new(
            "Your record was reviewed",
            "Our team reviewed your record[ for {cause}]. Open My reputation to read their note."),
        // FUP-286: the arrival check-ins of the pickup.
        [NotificationTypes.PickupReminder] = new(
            "Reminder: check in for the pickup",
            "The pickup check-in[ for {qty} {crop}] closes[ at {deadline}]. Please open the order and check in."),
        [NotificationTypes.TruckerArrived] = new(
            "The trucker has arrived",
            "Trucker {trucker} has arrived to collect the order[ of {qty} {crop}]. Please have the crops and your QR code ready."),
        [NotificationTypes.BuyerArrived] = new(
            "The buyer has arrived",
            "Buyer {buyer} has arrived to collect the order[ of {qty} {crop}]. Please have the crops and your QR code ready."),
        [NotificationTypes.CropsReady] = new(
            "The crops are ready",
            "Farmer {farmer} says the crops[ for the order of {qty} {crop}] are ready for pickup."),
        // FUP-338: the drop-off check-in; {deadline} is T9.
        [NotificationTypes.DeliveryArrived] = new(
            "The truck has arrived",
            "Trucker {trucker} has arrived. Please confirm or report a problem[ by {deadline}]; after that it may be confirmed for you."),
        [NotificationTypes.DeliveryConfirmReminder] = new(
            "Reminder: confirm your delivery",
            "Please confirm the delivery[ of {qty} {crop}] or report a problem[ by {deadline}]. If you do neither, it may be confirmed for you."),
        // GCR-12: one text, no name (the notifier cannot know which ratee is unrated).
        [NotificationTypes.RatingReminder] = new(
            "Rate your order",
            "Tell others how your order went."),
        // FUP-332 and FUP-361: an admin re-opened the pickup; {deadline} is the new pickupDeadlineAt. To the parties
        // who check in (the trucker or the self-pickup buyer, and the farmer).
        [NotificationTypes.PickupReopened] = new(
            "Pickup open again",
            "Our team opened the pickup[ of {qty} {crop}] again.[ New deadline: {deadline}.] Open the order to see what to do."),
        // The same re-open, to the trip order's buyer: nothing to do, no deadline.
        [NotificationTypes.PickupReopenedInfo] = new(
            "Pickup open again",
            "Our team opened the pickup[ of {qty} {crop}] again for the trucker and the farmer. Nothing to do for you."),
        // FUP-342: an admin cancelled the delivery after pickup, once its money was settled.
        [NotificationTypes.DeliveryCancelled] = new(
            "Delivery cancelled",
            "Our team cancelled the delivery[ of {qty} {crop}] after pickup. Its money was already settled. Open the order for details.")
    };

    /// <summary>
    /// FUP-286: a pickup judged for an admin (both checked in and nothing scanned, or an arrival that could not be
    /// measured), to all three parties. Declared before the table that uses it (static fields start in order).
    /// </summary>
    private static readonly Template EnPickupReview = new(
        "Pickup under review",
        "The pickup[ of {qty} {crop}] was not confirmed with the QR code. Our team is checking it; the money stays held.");

    /// <summary>
    /// FUP-286 and FUP-338: the words of a judged pickup or drop-off, by <see cref="ReasonKey"/>. Plain and without
    /// blame: what the check-ins show, never who is at fault. am and om are machine drafted and await native review.
    /// </summary>
    private static readonly Dictionary<string, Template> EnByReason = new(StringComparer.Ordinal)
    {
        [ReasonKey(NotificationTypes.TransportFailed, PickupJudgement.TruckerNoShowFailure)] = new(
            "The trucker did not check in",
            "The trucker did not check in at the farm[ for {qty} {crop}]. Please decide[ by {deadline}]. You can cancel for a full refund."),
        [ReasonKey(NotificationTypes.TransportFailedKeepCrops, PickupJudgement.TruckerNoShowFailure)] = new(
            "The trucker did not check in",
            "The trucker did not check in at your farm[ for {qty} {crop}]. Please keep the crops until the buyer decides."),
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.TruckerNoShow)] = new(
            "Pickup check-in missed",
            "No arrival check-in reached us by the deadline[ for {qty} {crop}]. The buyer now decides. If you were there, contact support."),
        [ReasonKey(NotificationTypes.OrderCancelled, PickupJudgement.FarmerNoShowReason)] = new(
            "Order cancelled",
            "The order[ of {qty} {crop}] was cancelled because the crops were not marked ready by the deadline. The money goes back to the buyer."),
        [ReasonKey(NotificationTypes.OrderCancelled, PickupJudgement.BuyerNoShowReason)] = new(
            "Order cancelled",
            "The order[ of {qty} {crop}] was cancelled because it was not collected by the deadline. The money goes back to the buyer, less any cancel fee."),
        [ReasonKey(NotificationTypes.OrderCancelled, BuyerCancelFee.CancelReason)] = new(
            "Buyer cancelled",
            "The buyer cancelled the order[ of {qty} {crop}].[ You are paid {amount} from the cancel fee.]"),
        [ReasonKey(NotificationTypes.PickupOverdue, PickupJudgement.Outcome.BothPresentNoScan)] = EnPickupReview,
        [ReasonKey(NotificationTypes.PickupOverdue, PickupJudgement.Outcome.UncheckedCheckIn)] = EnPickupReview,
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.BothPresentNoScan)] = EnPickupReview,
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.UncheckedCheckIn)] = EnPickupReview,
        [ReasonKey(NotificationTypes.Delivered, DropoffJudgement.Outcome.AutoConfirmed)] = new(
            "Delivery confirmed for you",
            "Your order[ of {qty} {crop}] was confirmed as delivered because there was no answer. If something is wrong, report it[ by {deadline}]."),
        [ReasonKey(NotificationTypes.DeliveredPayoutPending, DropoffJudgement.Outcome.AutoConfirmed)] = new(
            "Delivered, payment coming",
            "The delivery[ of {qty} {crop}] was confirmed by the system after the buyer did not answer. You are paid after the 48 hour check."),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.OverdueReason)] = new(
            "Delivery under review",
            "The delivery[ of {qty} {crop}] was not recorded by its deadline. Our team is checking it; the money stays held."),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.SilentBuyerReason)] = new(
            "Delivery under review",
            "The delivery[ of {qty} {crop}] was not confirmed after the truck arrived. Our team is checking it; the money stays held."),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.OutOfRangeReason)] = new(
            "Delivery under review",
            "The truck's arrival[ for {qty} {crop}] could not be matched to the drop-off place. Our team is checking it; the money stays held."),
        // FUP-400: the money could be neither frozen nor confirmed, so the text says nothing of it.
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.Outcome.Queued)] = new(
            "Delivery under review",
            "Our team is checking the delivery[ of {qty} {crop}] and will decide what happens next.")
    };

    /// <summary>
    /// FUP-195: the words of <c>appeal_decided</c> by the admin's decision (<c>excused</c>, <c>upheld</c>). The note
    /// itself is never in the push (it can be long and a lock screen is not private): the inbox and My reputation show
    /// it. am and om are machine drafted and await native review.
    /// </summary>
    private static readonly Dictionary<string, Template> EnByDecision = new(StringComparer.Ordinal)
    {
        [ReputationService.DecisionExcused] = new(
            "Penalty points removed",
            "Our team removed the points[ for {cause}]. Open My reputation to read their note."),
        [ReputationService.DecisionUpheld] = new(
            "The penalty points stay",
            "Our team reviewed the points[ for {cause}] and kept them. Open My reputation to read their note.")
    };

    private static readonly Dictionary<string, Template> AmByDecision = new(StringComparer.Ordinal)
    {
        [ReputationService.DecisionExcused] = new(
            "የቅጣት ነጥብ ተነስቷል",
            "ቡድናችን[ {cause} ምክንያት የተሰጠውን] የቅጣት ነጥብ አንስቷል። ማስታወሻቸውን ለማንበብ የእኔ ዝና የሚለውን ይክፈቱ።"),
        [ReputationService.DecisionUpheld] = new(
            "የቅጣት ነጥቡ ይቆያል",
            "ቡድናችን[ {cause} ምክንያት የተሰጠውን] የቅጣት ነጥብ መርምሮ አጽንቶታል። ማስታወሻቸውን ለማንበብ የእኔ ዝና የሚለውን ይክፈቱ።")
    };

    private static readonly Dictionary<string, Template> OmByDecision = new(StringComparer.Ordinal)
    {
        [ReputationService.DecisionExcused] = new(
            "Qabxiin adabbii haqameera",
            "Gareen keenya qabxii adabbii[ sababa {cause}] haqeera. Yaadannoo dubbisuuf Maqaa Gaarii Koo banaa."),
        [ReputationService.DecisionUpheld] = new(
            "Qabxiin adabbii ni tura",
            "Gareen keenya qabxii adabbii[ sababa {cause}] sakatta'ee cimseera. Yaadannoo dubbisuuf Maqaa Gaarii Koo banaa.")
    };

    private static readonly Dictionary<string, Template> Am = new(StringComparer.Ordinal)
    {
        [NotificationTypes.PaymentConfirmed] = new(
            "ክፍያዎ ደርሷል",
            "[ለ{qty} {crop} ]የከፈሉት ገንዘብ[ {amount}] በጥንቃቄ ተይዟል። ገበሬው መልስ ሲሰጥ እናሳውቅዎታለን።"),
        [NotificationTypes.OrderRequest] = new(
            "አዲስ ትዕዛዝ[: {qty} {crop}]",
            "ገዢ {buyer}[ ለእርስዎ {amount}] ከፍለዋል፤ ገንዘቡ እስከ ርክክብ በጥንቃቄ ይቆያል። እባክዎ[ እስከ {deadline}] ይቀበሉ ወይም ውድቅ ያድርጉ።"),
        [NotificationTypes.FarmerAccepted] = new(
            "ገበሬው ትዕዛዝዎን ተቀብለዋል",
            "ገበሬ {farmer}[ የ{qty} {crop}] ትዕዛዝዎን ተቀብለዋል። አሁን የጭነት መኪና ሹፌሩን እየጠየቅን ነው።"),
        [NotificationTypes.TransportRequest] = new(
            "የማጓጓዝ ጥያቄ[: {qty} {crop}]",
            "ገበሬ {farmer} በጉዞዎ ላይ ያለ ትዕዛዝ ተቀብለዋል። እባክዎ[ እስከ {deadline}] ይቀበሉ ወይም ውድቅ ያድርጉ።"),
        [NotificationTypes.OrderConfirmed] = new(
            "ትዕዛዙ ተረጋግጧል",
            "ሁሉም ወገኖች[ የ{qty} {crop}] ትዕዛዙን አረጋግጠዋል።[ የሚነሳበት ቀን: {pickup}።]"),
        [NotificationTypes.OrderRejected] = new(
            "ትዕዛዙ ውድቅ ሆኗል",
            "ገበሬ {farmer}[ የ{qty} {crop}] ትዕዛዝዎን አልተቀበሉም። ገንዘብዎ ይመለስልዎታል።"),
        [NotificationTypes.TransportFailed] = new(
            "ማጓጓዣ አልተገኘም",
            "የጭነት መኪና ሹፌሩ[ የ{qty} {crop}] ትዕዛዝዎን ማጓጓዝ አልቻለም። እባክዎ[ እስከ {deadline}] ይወስኑ፤ ከሰረዙ ገንዘብዎ ሙሉ በሙሉ ይመለሳል።"),
        [NotificationTypes.TransportFailedKeepCrops] = new(
            "ማጓጓዣው ቀርቷል",
            "የጭነት መኪና ሹፌሩ ትዕዛዙን አቋርጧል።[ ትዕዛዝ: {qty} {crop}።] ገዢው እስኪወስን ድረስ እባክዎ ሰብሉን ይያዙ።"),
        [NotificationTypes.RequestExpired] = new(
            "ጥያቄው ተዘግቷል",
            "በጊዜው መልስ ስላልተሰጠ ጥያቄው ተዘግቷል።[ ትዕዛዝ: {qty} {crop}።]"),
        [NotificationTypes.RequestOnHold] = new(
            "ጥያቄው ለጊዜው ቆሟል",
            "ለዚህ ትዕዛዝ ማጓጓዣ አልተገኘም።[ ትዕዛዝ: {qty} {crop}።] ገዢው እየወሰነ ስለሆነ አሁን መልስ መስጠት አያስፈልግዎትም።"),
        [NotificationTypes.OrderCancelled] = new(
            "ትዕዛዙ ተሰርዟል",
            "[የ{qty} {crop} ]ትዕዛዙ ተሰርዟል። የተያዘ ገንዘብ ካለ ለገዢው ይመለሳል።"),
        [NotificationTypes.OrderExpiredUnpaid] = new(
            "ትዕዛዙ ተዘግቷል",
            "[የ{qty} {crop} ]ትዕዛዝዎ በጊዜው ስላልተከፈለ ተዘግቷል። አዲስ ትዕዛዝ ማስገባት ይችላሉ።"),
        [NotificationTypes.OrderCommissionChanged] = new(
            "የትዕዛዙ ጠቅላላ ዋጋ ተቀይሯል",
            "[የ{qty} {crop} ]ትዕዛዝዎ የመድረክ ኮሚሽን ተቀይሯል።[ አሁን {rate} ነው።][ አዲሱ ጠቅላላ፦ {amount}።] እስካሁን ምንም አልተከፈለም።"),
        [NotificationTypes.PaymentFailed] = new(
            "ክፍያው አልተሳካም",
            "ክፍያዎ[ {amount}] አልተሳካም። እባክዎ በመተግበሪያው እንደገና ይሞክሩ።"),
        [NotificationTypes.RequestReminder] = new(
            "ማስታወሻ: መልስዎ ያስፈልጋል",
            "[የ{qty} {crop} ]ትዕዛዙ መልስዎን እየጠበቀ ነው።[ እባክዎ እስከ {deadline} ይመልሱ።]"),
        [NotificationTypes.PickupOverdue] = new(
            "ሰብሉ በጊዜው አልተነሳም",
            "[የ{qty} {crop} ]ትዕዛዝዎ በጊዜው አልተነሳም። አማራጮችዎን ለማየት መተግበሪያውን ይክፈቱ፤ ገንዘብዎን ሙሉ በሙሉ ማስመለስ ይችላሉ።"),
        [NotificationTypes.PickupMissed] = new(
            "የመጫኛ ጊዜው አልፏል",
            "[የ{qty} {crop} ]ትዕዛዙ በጊዜው አልተነሳም። ገዢው አሁን ትዕዛዙን ሰርዞ ገንዘቡን ማስመለስ ይችላል።"),
        [NotificationTypes.DeliveryScheduled] = new(
            "ማጓጓዣ ተዘጋጅቷል",
            "የጭነት መኪና ሹፌር {trucker}[ የ{qty} {crop}] ትዕዛዙን ያጓጉዛሉ።[ የሚነሳበት ቀን: {pickup}።]"),
        [NotificationTypes.BuyerCollecting] = new(
            "ገዢው ሊወስዱ ይመጣሉ",
            "ገዢ {buyer}[ የ{qty} {crop}] ትዕዛዙን ከእርስዎ ይወስዳሉ። እባክዎ ሰብሉን ያዘጋጁ።"),
        [NotificationTypes.PickedUp] = new(
            "ሰብሉ ተነስቷል",
            "[የ{qty} {crop} ]ትዕዛዝዎ ከገበሬው ተነስቷል።"),
        [NotificationTypes.HandoffRecorded] = new(
            "ርክክቡ ተመዝግቧል",
            "[የ{qty} {crop} ]ርክክቡ ተመዝግቧል። ገዢው ሰብሉን ከተረከበ በኋላ ይከፈልዎታል።"),
        [NotificationTypes.InTransit] = new(
            "በመንገድ ላይ ነው",
            "[የ{qty} {crop} ]ትዕዛዝዎ ወደ እርስዎ በመንገድ ላይ ነው።"),
        [NotificationTypes.TruckNearby] = new(
            "የጭነት መኪናው ቀርቧል",
            "የጭነት መኪና ሹፌር {trucker} ወደ እርስዎ ቀርበዋል[፤ {km} ይቀራቸዋል][፤ በ{minutes} ደቂቃ ገደማ ይደርሳሉ]። እባክዎ ሰብሉን ለመረከብ ይዘጋጁ።"),
        [NotificationTypes.Delivered] = new(
            "ትዕዛዝዎ ደርሷል",
            "[የ{qty} {crop} ]ትዕዛዝዎ ደርሷል። ችግር ካለ[ እስከ {deadline}] ያሳውቁ፤ ካልሆነ ገበሬው ይከፈላቸዋል።"),
        [NotificationTypes.DeliveredPayoutPending] = new(
            "ደርሷል፤ ክፍያዎ ይመጣል",
            "[የ{qty} {crop} ]ትዕዛዙ ደርሷል። የገዢው የ48 ሰዓት ማረጋገጫ ካለቀ በኋላ ክፍያዎ ይላካል።"),
        [NotificationTypes.OrderSettled] = new(
            "ትዕዛዙ ተጠናቋል",
            "[የ{qty} {crop} ]ትዕዛዙ ተጠናቋል፤ ሁሉም ተከፍሏቸዋል። እናመሰግናለን።"),
        [NotificationTypes.RefundSent] = new(
            "ገንዘብዎ ተመልሷል",
            "ተመላሽ ገንዘብዎ[ {amount}] ተልኮልዎታል።"),
        [NotificationTypes.PayoutSent] = new(
            "ክፍያ ተልኳል",
            "ክፍያዎ[ {amount}] ተልኮልዎታል። እናመሰግናለን።"),
        [NotificationTypes.PayoutBlocked] = new(
            "ክፍያዎ ቆሟል",
            "ክፍያዎ[ {amount}] እየጠበቀ ነው። {hint}"),
        [NotificationTypes.PayoutProcessing] = new(
            "ክፍያዎ እየተሰራ ነው",
            "ቡድናችን ክፍያዎን[ {amount}] በእጅ እየላከ ነው። ጥቂት ቀናት ሊወስድ ይችላል።"),
        [NotificationTypes.DisputeOpened] = new(
            "ችግር ሪፖርት ተደርጓል",
            "[የ{qty} {crop} ]ትዕዛዝዎ ላይ ችግር ሪፖርት ተደርጓል። ቡድናችን እስኪወስን ድረስ ገንዘቡ ተይዞ ይቆያል።"),
        [NotificationTypes.DisputeReceived] = new(
            "ሪፖርትዎ ደርሶናል",
            "ሪፖርትዎ ደርሶናል። ቡድናችን እስኪወስን ድረስ ገንዘቡ ተይዞ ይቆያል።"),
        [NotificationTypes.DisputeResolved] = new(
            "ውሳኔ ተሰጥቷል",
            "ቡድናችን ሪፖርት በተደረገው ችግር ላይ ወስኗል። {decision}"),
        [NotificationTypes.UnderReview] = new(
            "ክፍያው እየተገመገመ ነው",
            "የትዕዛዝዎ ክፍያ በቡድናችን እየተመረመረ ነው። ሲጠናቀቅ እናሳውቅዎታለን።"),
        [NotificationTypes.PenaltyRecorded] = new(
            "የቅጣት ነጥብ ተጨምሯል",
            "[{cause} ምክንያት ]የቅጣት ነጥብ ተጨምሯል።[ የተጨመረ፦ {points}።][ ጠቅላላ፦ {total}።] ምክንያቱን ለማየት ወይም ይግባኝ ለማለት የእኔ ዝና የሚለውን ይክፈቱ።"),
        [NotificationTypes.TierChanged] = new(
            "ዝናዎ ተቀይሯል",
            "{tierline}[ ከ{until} በኋላ እንደገና አዲስ ትዕዛዝ መቀበል ይችላሉ።]"),
        // FUP-195 (machine drafted, native review owed).
        [NotificationTypes.AppealDecided] = new(
            "መዝገብዎ ተመርምሯል",
            "ቡድናችን[ {cause} ምክንያት የተመዘገበውን] መዝገብዎን መርምሯል። ማስታወሻቸውን ለማንበብ የእኔ ዝና የሚለውን ይክፈቱ።"),
        // FUP-286 and FUP-338 (machine drafted, native review owed).
        [NotificationTypes.PickupReminder] = new(
            "ማስታወሻ: የመጫኛ ማረጋገጫ",
            "[የ{qty} {crop} ]የመጫኛ ማረጋገጫው[ {deadline} ላይ] ይዘጋል። እባክዎ ትዕዛዙን ከፍተው ያረጋግጡ።"),
        [NotificationTypes.TruckerArrived] = new(
            "የጭነት መኪና ሹፌሩ ደርሰዋል",
            "የጭነት መኪና ሹፌር {trucker}[ የ{qty} {crop}] ትዕዛዙን ለመውሰድ ደርሰዋል። እባክዎ ሰብሉንና የQR ኮድዎን ያዘጋጁ።"),
        [NotificationTypes.BuyerArrived] = new(
            "ገዢው ደርሰዋል",
            "ገዢ {buyer}[ የ{qty} {crop}] ትዕዛዙን ለመውሰድ ደርሰዋል። እባክዎ ሰብሉንና የQR ኮድዎን ያዘጋጁ።"),
        [NotificationTypes.CropsReady] = new(
            "ሰብሉ ዝግጁ ነው",
            "ገበሬ {farmer}[ የ{qty} {crop}] ሰብሉ ለመጫን ዝግጁ መሆኑን አሳውቀዋል።"),
        [NotificationTypes.DeliveryArrived] = new(
            "የጭነት መኪናው ደርሷል",
            "የጭነት መኪና ሹፌር {trucker} ደርሰዋል። እባክዎ[ እስከ {deadline}] ያረጋግጡ ወይም ችግር ያሳውቁ፤ ከዚያ በኋላ ለእርስዎ ሊረጋገጥ ይችላል።"),
        [NotificationTypes.DeliveryConfirmReminder] = new(
            "ማስታወሻ: ርክክቡን ያረጋግጡ",
            "እባክዎ[ የ{qty} {crop}] ርክክቡን[ እስከ {deadline}] ያረጋግጡ ወይም ችግር ያሳውቁ። ሁለቱንም ካላደረጉ ለእርስዎ ሊረጋገጥ ይችላል።"),
        // GCR-12 (machine drafted, native review owed: GCR-14).
        [NotificationTypes.RatingReminder] = new(
            "ትዕዛዝዎን ደረጃ ይስጡ",
            "ትዕዛዝዎ እንዴት እንደነበር ለሌሎች ያሳውቁ።"),
        // FUP-332, FUP-361 and FUP-342 (machine drafted, native review owed: FUP-631).
        [NotificationTypes.PickupReopened] = new(
            "መጫኛው እንደገና ተከፍቷል",
            "ቡድናችን[ የ{qty} {crop}] መጫኛውን እንደገና ከፍቷል።[ አዲሱ የመጨረሻ ጊዜ: {deadline}።] ምን ማድረግ እንዳለብዎ ለማየት ትዕዛዙን ይክፈቱ።"),
        [NotificationTypes.PickupReopenedInfo] = new(
            "መጫኛው እንደገና ተከፍቷል",
            "ቡድናችን[ የ{qty} {crop}] መጫኛውን ለጭነት መኪና ሹፌሩና ለገበሬው እንደገና ከፍቷል። እርስዎ ምንም ማድረግ አያስፈልግዎትም።"),
        [NotificationTypes.DeliveryCancelled] = new(
            "ማጓጓዣው ተሰርዟል",
            "ቡድናችን[ የ{qty} {crop}] ማጓጓዣውን ከተጫነ በኋላ ሰርዞታል። ገንዘቡ ቀደም ብሎ ተወስኗል። ዝርዝሩን ለማየት ትዕዛዙን ይክፈቱ።")
    };

    private static readonly Template AmPickupReview = new(
        "መጫኛው እየተጣራ ነው",
        "[የ{qty} {crop} ]መጫኛው በQR ኮድ አልተረጋገጠም። ቡድናችን እያጣራው ነው፤ ገንዘቡ ተይዞ ይቆያል።");

    private static readonly Dictionary<string, Template> AmByReason = new(StringComparer.Ordinal)
    {
        [ReasonKey(NotificationTypes.TransportFailed, PickupJudgement.TruckerNoShowFailure)] = new(
            "የጭነት መኪና ሹፌሩ አላረጋገጠም",
            "የጭነት መኪና ሹፌሩ[ ለ{qty} {crop}] እርሻው ላይ መድረሱን አላረጋገጠም። እባክዎ[ እስከ {deadline}] ይወስኑ፤ ከሰረዙ ገንዘብዎ ሙሉ በሙሉ ይመለሳል።"),
        [ReasonKey(NotificationTypes.TransportFailedKeepCrops, PickupJudgement.TruckerNoShowFailure)] = new(
            "የጭነት መኪና ሹፌሩ አላረጋገጠም",
            "የጭነት መኪና ሹፌሩ[ ለ{qty} {crop}] እርሻዎ ላይ መድረሱን አላረጋገጠም። ገዢው እስኪወስን ድረስ እባክዎ ሰብሉን ይያዙ።"),
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.TruckerNoShow)] = new(
            "የመድረስ ማረጋገጫ አልደረሰም",
            "[ለ{qty} {crop} ]እስከ መጨረሻው ጊዜ የመድረስ ማረጋገጫ አልደረሰንም። አሁን ገዢው ይወስናል። እዚያ ከነበሩ ድጋፍ ሰጪዎችን ያነጋግሩ።"),
        [ReasonKey(NotificationTypes.OrderCancelled, PickupJudgement.FarmerNoShowReason)] = new(
            "ትዕዛዙ ተሰርዟል",
            "[የ{qty} {crop} ]ትዕዛዙ ተሰርዟል፤ እስከ መጨረሻው ጊዜ ሰብሉ ዝግጁ መሆኑ አልተረጋገጠም። ገንዘቡ ለገዢው ይመለሳል።"),
        [ReasonKey(NotificationTypes.OrderCancelled, PickupJudgement.BuyerNoShowReason)] = new(
            "ትዕዛዙ ተሰርዟል",
            "[የ{qty} {crop} ]ትዕዛዙ እስከ መጨረሻው ጊዜ ስላልተወሰደ ተሰርዟል። ገንዘቡ ለገዢው ይመለሳል፤ የስረዛ ክፍያ ካለ ይቀነሳል።"),
        [ReasonKey(NotificationTypes.OrderCancelled, BuyerCancelFee.CancelReason)] = new(
            "ገዢው ትዕዛዙን ሰርዟል",
            "ገዢው [የ{qty} {crop} ]ትዕዛዙን ሰርዟል።[ ከስረዛ ክፍያው {amount} ይከፈልዎታል።]"),
        [ReasonKey(NotificationTypes.PickupOverdue, PickupJudgement.Outcome.BothPresentNoScan)] = AmPickupReview,
        [ReasonKey(NotificationTypes.PickupOverdue, PickupJudgement.Outcome.UncheckedCheckIn)] = AmPickupReview,
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.BothPresentNoScan)] = AmPickupReview,
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.UncheckedCheckIn)] = AmPickupReview,
        [ReasonKey(NotificationTypes.Delivered, DropoffJudgement.Outcome.AutoConfirmed)] = new(
            "ርክክቡ ለእርስዎ ተረጋግጧል",
            "ምላሽ ስላልተሰጠ[ የ{qty} {crop}] ትዕዛዝዎ እንደደረሰ ተረጋግጧል። ችግር ካለ[ እስከ {deadline}] ያሳውቁ።"),
        [ReasonKey(NotificationTypes.DeliveredPayoutPending, DropoffJudgement.Outcome.AutoConfirmed)] = new(
            "ደርሷል፤ ክፍያዎ ይመጣል",
            "ገዢው ምላሽ ስላልሰጡ[ የ{qty} {crop}] ርክክቡ በሲስተሙ ተረጋግጧል። ከ48 ሰዓት ማረጋገጫ በኋላ ይከፈልዎታል።"),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.OverdueReason)] = new(
            "ርክክቡ እየተጣራ ነው",
            "[የ{qty} {crop} ]ርክክቡ እስከ መጨረሻው ጊዜ አልተመዘገበም። ቡድናችን እያጣራው ነው፤ ገንዘቡ ተይዞ ይቆያል።"),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.SilentBuyerReason)] = new(
            "ርክክቡ እየተጣራ ነው",
            "[የ{qty} {crop} ]ርክክቡ የጭነት መኪናው ከደረሰ በኋላ አልተረጋገጠም። ቡድናችን እያጣራው ነው፤ ገንዘቡ ተይዞ ይቆያል።"),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.OutOfRangeReason)] = new(
            "ርክክቡ እየተጣራ ነው",
            "የጭነት መኪናው መድረስ[ ለ{qty} {crop}] ከማውረጃ ቦታው ጋር ሊገናኝ አልቻለም። ቡድናችን እያጣራው ነው፤ ገንዘቡ ተይዞ ይቆያል።"),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.Outcome.Queued)] = new(
            "ርክክቡ እየተጣራ ነው",
            "ቡድናችን[ የ{qty} {crop}] ርክክቡን እያጣራ ነው፤ ቀጥሎ የሚሆነውን ይወስናል።")
    };

    private static readonly Dictionary<string, Template> Om = new(StringComparer.Ordinal)
    {
        [NotificationTypes.PaymentConfirmed] = new(
            "Kaffaltiin gaheera",
            "Kaffaltiin keessan[ {amount}] nageenyaan qabameera.[ Ajaja: {crop} {qty}.] Yeroo qonnaan bulaan deebii kennu isinitti himna."),
        [NotificationTypes.OrderRequest] = new(
            "Ajaja haaraa[: {crop} {qty}]",
            "Bitataan {buyer}[ {amount} isiniif] kaffaleera, nageenyaan qabame. Maaloo[ hanga {deadline} tti] fudhadhaa ykn didaa."),
        [NotificationTypes.FarmerAccepted] = new(
            "Qonnaan bulaan fudhateera",
            "Qonnaan bulaan {farmer} ajaja keessan[ {crop} {qty}] fudhateera. Amma konkolaataa fe'aa gaafachaa jirra."),
        [NotificationTypes.TransportRequest] = new(
            "Gaaffii geejjibaa[: {crop} {qty}]",
            "Qonnaan bulaan {farmer} ajaja imala keessanii fudhateera. Maaloo[ hanga {deadline} tti] fudhadhaa ykn didaa."),
        [NotificationTypes.OrderConfirmed] = new(
            "Ajajni mirkanaa'eera",
            "Qaamoleen hundi ajaja[ {crop} {qty}] irratti waliigalaniiru.[ Guyyaa fudhannaa: {pickup}.]"),
        [NotificationTypes.OrderRejected] = new(
            "Ajajni didameera",
            "Qonnaan bulaan {farmer} ajaja keessan[ {crop} {qty}] hin fudhanne. Maallaqni keessan isiniif deebi'a."),
        [NotificationTypes.TransportFailed] = new(
            "Geejjibni hin argamne",
            "Konkolaataan ajaja keessan fe'uu hin danda'u. Maaloo[ hanga {deadline} tti] murteessaa. Yoo haqxan maallaqni guutuun deebi'a."),
        [NotificationTypes.TransportFailedKeepCrops] = new(
            "Geejjibni addaan citeera",
            "Konkolaataan fe'aa ajaja[ {crop} {qty}] dhiiseera. Hanga bitataan murteessutti maaloo midhaan qabadhaa."),
        [NotificationTypes.RequestExpired] = new(
            "Gaaffiin cufameera",
            "Yeroon deebii waan darbeef gaaffiin ajaja[ {crop} {qty}] cufameera."),
        [NotificationTypes.RequestOnHold] = new(
            "Gaaffiin yeroof dhaabateera",
            "Ajaja[ {crop} {qty}] geejjibni hin argamne, kanaaf bitataan murteessaa jira. Amma deebii kennuun isin hin barbaachisu."),
        [NotificationTypes.OrderCancelled] = new(
            "Ajajni haqameera",
            "Ajajni[ {crop} {qty}] haqameera. Maallaqni qabame yoo jiraate bitataaf deebi'a."),
        [NotificationTypes.OrderExpiredUnpaid] = new(
            "Ajajni cufameera",
            "Ajajni keessan[ {crop} {qty}] yeroodhaan waan hin kaffalamneef cufameera. Ajaja haaraa galchuu dandeessu."),
        [NotificationTypes.OrderCommissionChanged] = new(
            "Waliigalli gatii ajajaa jijjiirameera",
            "Komishiiniin waltajjii ajaja keessanii[ {crop} {qty}] jijjiirameera.[ Amma {rate}.][ Waliigala haaraa: {amount}.] Homtuu hin kaffalamne."),
        [NotificationTypes.PaymentFailed] = new(
            "Kaffaltiin hin milkoofne",
            "Kaffaltiin keessan[ {amount}] hin milkoofne. Maaloo appii keessatti irra deebi'aa yaalaa."),
        [NotificationTypes.RequestReminder] = new(
            "Yaadachiisa: deebiin keessan barbaachisa",
            "Ajajni[ {crop} {qty}] deebii keessan eegaa jira.[ Maaloo hanga {deadline} tti deebisaa.]"),
        [NotificationTypes.PickupOverdue] = new(
            "Midhaan yeroodhaan hin fudhatamne",
            "Ajajni keessan[ {crop} {qty}] yeroodhaan hin fudhatamne. Appii banaa: ajaja haqxanii maallaqa guutuu deebifachuu dandeessu."),
        [NotificationTypes.PickupMissed] = new(
            "Fudhannaan darbeera",
            "Ajajni[ {crop} {qty}] yeroodhaan hin fudhatamne. Bitataan amma ajaja haqee maallaqa deebifachuu danda'a."),
        [NotificationTypes.DeliveryScheduled] = new(
            "Geejjibni qophaa'eera",
            "Konkolaataan fe'aa {trucker} ajaja[ {crop} {qty}] ni geessa.[ Guyyaa fudhannaa: {pickup}.]"),
        [NotificationTypes.BuyerCollecting] = new(
            "Bitataan dhufaa jira",
            "Bitataan {buyer} ajaja[ {crop} {qty}] isin biraa ni fudhata. Maaloo midhaan qopheessaa."),
        [NotificationTypes.PickedUp] = new(
            "Midhaan fudhatameera",
            "Ajajni keessan[ {crop} {qty}] qonnaan bulaa biraa fudhatameera."),
        [NotificationTypes.HandoffRecorded] = new(
            "Kenniinsi galmeeffameera",
            "Kenniinsi ajaja[ {crop} {qty}] galmeeffameera. Erga bitataan midhaan fudhatee booda isiniif ni kaffalama."),
        [NotificationTypes.InTransit] = new(
            "Daandii irra jira",
            "Ajajni keessan[ {crop} {qty}] gara keessan daandii irra jira."),
        [NotificationTypes.TruckNearby] = new(
            "Konkolaataan dhihaateera",
            "Konkolaataan fe'aa {trucker} dhihaateera[, {km} hafa][, gara daqiiqaa {minutes} keessatti ga'a]. Midhaan fudhachuuf qophaa'aa."),
        [NotificationTypes.Delivered] = new(
            "Ajajni ga'eera",
            "Ajajni[ {crop} {qty}] ga'eera. Rakkoon yoo jiraate[ hanga {deadline} tti] gabaasaa; yoo hin jiraanne qonnaan bulaaf kaffalama."),
        [NotificationTypes.DeliveredPayoutPending] = new(
            "Ga'eera, kaffaltiin ni dhufa",
            "Ajajni[ {crop} {qty}] ga'eera. Mirkaneessa bitataa sa'aatii 48 booda kaffaltiin keessan ni ergama."),
        [NotificationTypes.OrderSettled] = new(
            "Ajajni xumurameera",
            "Ajajni[ {crop} {qty}] xumurameera; hundi kaffalameera. Galatoomaa."),
        [NotificationTypes.RefundSent] = new(
            "Maallaqni deebi'eera",
            "Maallaqni keessan[ {amount}] isiniif deebi'eera."),
        [NotificationTypes.PayoutSent] = new(
            "Kaffaltiin ergameera",
            "Kaffaltiin keessan[ {amount}] isiniif ergameera. Galatoomaa."),
        [NotificationTypes.PayoutBlocked] = new(
            "Kaffaltiin dhaabateera",
            "Kaffaltiin keessan[ {amount}] eegaa jira. {hint}"),
        [NotificationTypes.PayoutProcessing] = new(
            "Kaffaltiin hojjetamaa jira",
            "Gareen keenya kaffaltii keessan[ {amount}] harkaan ergaa jira. Guyyoota muraasa fudhachuu danda'a."),
        [NotificationTypes.DisputeOpened] = new(
            "Rakkoon gabaafameera",
            "Ajaja keessan[ {crop} {qty}] irratti rakkoon gabaafameera. Hanga gareen keenya murteessutti maallaqni qabamee tura."),
        [NotificationTypes.DisputeReceived] = new(
            "Gabaasni keessan nu gaheera",
            "Gabaasni keessan nu gaheera. Hanga gareen keenya murteessutti maallaqni qabamee tura."),
        [NotificationTypes.DisputeResolved] = new(
            "Murteen kennameera",
            "Gareen keenya rakkoo gabaafame irratti murteesseera. {decision}"),
        [NotificationTypes.UnderReview] = new(
            "Kaffaltiin sakatta'amaa jira",
            "Kaffaltiin ajaja keessanii gareen keenyaan sakatta'amaa jira. Yeroo xumuramu isinitti himna."),
        [NotificationTypes.PenaltyRecorded] = new(
            "Qabxiin adabbii dabalameera",
            "Qabxiin adabbii dabalameera[ sababa {cause}].[ Dabalame: {points}.][ Waliigala: {total}.] Sababa beekuuf ykn iyyachuuf Maqaa Gaarii Koo banaa."),
        [NotificationTypes.TierChanged] = new(
            "Maqaan gaariin keessan jijjiirameera",
            "{tierline}[ Erga {until} booda ajaja haaraa fudhachuu dandeessu.]"),
        // FUP-195 (machine drafted, native review owed).
        [NotificationTypes.AppealDecided] = new(
            "Galmeen keessan sakatta'ameera",
            "Gareen keenya galmee keessan[ sababa {cause}] sakatta'eera. Yaadannoo dubbisuuf Maqaa Gaarii Koo banaa."),
        // FUP-286 and FUP-338 (machine drafted, native review owed).
        [NotificationTypes.PickupReminder] = new(
            "Yaadachiisa: mirkaneessa fudhannaa",
            "Mirkaneessi fudhannaa[ ajaja {crop} {qty}][ {deadline} tti] cufama. Maaloo ajaja banaatii mirkaneessaa."),
        [NotificationTypes.TruckerArrived] = new(
            "Konkolaataan fe'aa ga'eera",
            "Konkolaataan fe'aa {trucker} ajaja[ {crop} {qty}] fudhachuuf ga'eera. Maaloo midhaan fi koodii QR keessan qopheessaa."),
        [NotificationTypes.BuyerArrived] = new(
            "Bitataan ga'eera",
            "Bitataan {buyer} ajaja[ {crop} {qty}] fudhachuuf ga'eera. Maaloo midhaan fi koodii QR keessan qopheessaa."),
        [NotificationTypes.CropsReady] = new(
            "Midhaan qophaa'eera",
            "Qonnaan bulaan {farmer} midhaan ajaja[ {crop} {qty}] fe'uuf qophaa'uu isaa beeksiseera."),
        [NotificationTypes.DeliveryArrived] = new(
            "Konkolaataan ga'eera",
            "{trucker} ga'eera.[ Hanga {deadline} tti] mirkaneessaa ykn rakkoo gabaasaa; sana booda isiniif mirkanaa'uu danda'a."),
        [NotificationTypes.DeliveryConfirmReminder] = new(
            "Yaadachiisa: geejjiba mirkaneessaa",
            "Maaloo geejjiba[ hanga {deadline} tti] mirkaneessaa ykn rakkoo gabaasaa; sana booda isiniif mirkanaa'uu danda'a."),
        // GCR-12 (machine drafted, native review owed: GCR-14).
        [NotificationTypes.RatingReminder] = new(
            "Ajaja keessan sadarkeessaa",
            "Ajajni keessan akkam akka ture warra kaaniif himaa."),
        // FUP-332, FUP-361 and FUP-342 (machine drafted, native review owed: FUP-631).
        [NotificationTypes.PickupReopened] = new(
            "Fudhannaan irra deebi'ee baname",
            "Gareen keenya fudhannaa[ {crop} {qty}] irra deebi'ee baneera.[ Yeroo dhumaa haaraa: {deadline}.] Ajaja banaatii ilaalaa."),
        [NotificationTypes.PickupReopenedInfo] = new(
            "Fudhannaan irra deebi'ee baname",
            "Gareen keenya fudhannaa[ {crop} {qty}] konkolaataa fe'aa fi qonnaan bulaaf irra deebi'ee baneera. Isin homaa gochuu hin qabdan."),
        [NotificationTypes.DeliveryCancelled] = new(
            "Geejjibni haqameera",
            "Gareen keenya geejjiba[ {crop} {qty}] erga fe'amee booda haqeera. Maallaqni isaa duraan murteeffameera. Bal'ina isaa ilaaluuf ajaja banaa.")
    };

    private static readonly Template OmPickupReview = new(
        "Fudhannaan sakatta'amaa jira",
        "Fudhannaan[ {crop} {qty}] koodii QR'n hin mirkanoofne. Gareen keenya ni qorata; maallaqni qabamee tura.");

    private static readonly Dictionary<string, Template> OmByReason = new(StringComparer.Ordinal)
    {
        [ReasonKey(NotificationTypes.TransportFailed, PickupJudgement.TruckerNoShowFailure)] = new(
            "Konkolaataan hin mirkaneessine",
            "Konkolaataan maasiitti ga'uu hin mirkaneessine. Maaloo[ hanga {deadline} tti] murteessaa; yoo haqxan maallaqni deebi'a."),
        [ReasonKey(NotificationTypes.TransportFailedKeepCrops, PickupJudgement.TruckerNoShowFailure)] = new(
            "Konkolaataan hin mirkaneessine",
            "Konkolaataan maasii keessanitti ga'uu hin mirkaneessine. Hanga bitataan murteessutti maaloo midhaan qabadhaa."),
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.TruckerNoShow)] = new(
            "Mirkaneessi ga'umsaa hin dhufne",
            "Hanga yeroo dhumaatti mirkaneessi ga'umsaa nu hin geenye. Amma bitataan murteessa. Achi turtan yoo ta'e deeggarsa quunnamaa."),
        [ReasonKey(NotificationTypes.OrderCancelled, PickupJudgement.FarmerNoShowReason)] = new(
            "Ajajni haqameera",
            "Ajajni[ {crop} {qty}] haqameera: hanga yeroo dhumaatti qophaa'uun midhaanii hin mirkanoofne. Maallaqni bitataaf deebi'a."),
        [ReasonKey(NotificationTypes.OrderCancelled, PickupJudgement.BuyerNoShowReason)] = new(
            "Ajajni haqameera",
            "Ajajni[ {crop} {qty}] yeroodhaan waan hin fudhatamneef haqameera. Maallaqni bitataaf deebi'a; kaffaltiin haqiinsaa yoo jiraate hir'ifama."),
        [ReasonKey(NotificationTypes.OrderCancelled, BuyerCancelFee.CancelReason)] = new(
            "Bitataan ajaja haqeera",
            "Bitataan ajaja[ {crop} {qty}] haqeera.[ Kaffaltii haqiinsaa irraa {amount} isiniif kaffalama.]"),
        [ReasonKey(NotificationTypes.PickupOverdue, PickupJudgement.Outcome.BothPresentNoScan)] = OmPickupReview,
        [ReasonKey(NotificationTypes.PickupOverdue, PickupJudgement.Outcome.UncheckedCheckIn)] = OmPickupReview,
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.BothPresentNoScan)] = OmPickupReview,
        [ReasonKey(NotificationTypes.PickupMissed, PickupJudgement.Outcome.UncheckedCheckIn)] = OmPickupReview,
        [ReasonKey(NotificationTypes.Delivered, DropoffJudgement.Outcome.AutoConfirmed)] = new(
            "Geejjibni isiniif mirkanaa'eera",
            "Deebiin waan hin jirreef ajajni keessan ga'uun isaa mirkanaa'eera. Rakkoon yoo jiraate[ hanga {deadline} tti] gabaasaa."),
        [ReasonKey(NotificationTypes.DeliveredPayoutPending, DropoffJudgement.Outcome.AutoConfirmed)] = new(
            "Ga'eera, kaffaltiin ni dhufa",
            "Bitataan deebii waan hin kenninef geejjibni sirnaan mirkanaa'eera. Mirkaneessa sa'aatii 48 booda kaffaltiin keessan ni ergama."),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.OverdueReason)] = new(
            "Geejjibni sakatta'amaa jira",
            "Geejjibni[ {crop} {qty}] hanga yeroo isaatti hin galmoofne. Gareen keenya ni qorata; maallaqni qabamee tura."),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.SilentBuyerReason)] = new(
            "Geejjibni sakatta'amaa jira",
            "Erga konkolaataan ga'ee booda geejjibni[ {crop} {qty}] hin mirkanoofne. Gareen keenya ni qorata; maallaqni qabamee tura."),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.OutOfRangeReason)] = new(
            "Geejjibni sakatta'amaa jira",
            "Ga'umsi konkolaataa[ {crop} {qty}] bakka buusuu waliin wal hin simne. Gareen keenya ni qorata; maallaqni qabamee tura."),
        [ReasonKey(NotificationTypes.DisputeOpened, DropoffJudgement.Outcome.Queued)] = new(
            "Geejjibni sakatta'amaa jira",
            "Gareen keenya geejjiba[ {crop} {qty}] qorachaa jira; itti aansee maal akka ta'u ni murteessa.")
    };
}
