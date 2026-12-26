namespace Crystall.Play;

/// <summary>SDL's keys as the numbers Windows has for them: those are what Crystall understands.</summary>
static class Keys
{
    public const int F11 = 68, LeftCtrl = 224, LeftAlt = 226;
    static readonly byte[] Punctuation = [0x0D, 0x1B, 8, 9, 0x20, 0xBD, 0xBB, 0xDB, 0xDD, 0xDC, 0xDC, 0xBA, 0xDE, 0xC0, 0xBC, 0xBE, 0xBF, 0x14]; // from 40
    static readonly byte[] Middle = [0x2C, 0x91, 0x13, 0x2D, 0x24, 0x21, 0x2E, 0x23, 0x22, 0x27, 0x25, 0x28, 0x26, 0x90, 0x6F, 0x6A, 0x6D, 0x6B, 0x0D]; // from 70
    static readonly byte[] Sides = [0xA2, 0xA0, 0xA4, 0x5B, 0xA3, 0xA1, 0xA5, 0x5C]; // from 224

    /// <param name="place">Where the key is.</param>
    /// <param name="letter">What it writes: Y and Z change places on a German keyboard.</param>
    public static int Windows(int place, int letter) => place switch
    {
        >= 4 and <= 29 => letter is >= 'a' and <= 'z' ? letter - 32 : place - 4 + 'A',
        >= 30 and <= 38 => place - 30 + '1',
        39 => '0',
        >= 40 and <= 57 => letter is >= 'a' and <= 'z' ? letter - 32 : Punctuation[place - 40], // M on a French one
        >= 58 and <= 69 => place - 58 + 0x70,
        >= 70 and <= 88 => Middle[place - 70],
        >= 89 and <= 97 => place - 89 + 0x61,
        98 => 0x60,
        99 => 0x6E,
        100 => 0xE2,
        >= 224 and <= 231 => Sides[place - 224],
        _ => 0,
    };
}
