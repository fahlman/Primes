import Foundation
// Each pass owns a fresh odd-only Eratosthenes sieve. Bit i represents 2i + 3,
// so the next odd multiple of p is p bits away. A set bit means composite.
// `Builtin` has the OR of a whole vector, which Swift's own `|` does one lane at a time.
import Builtin

final class PrimeSieve {
    private let limit: Int
    private let oddCount: Int
    private let byteCount: Int
    private let storage: UnsafeMutablePointer<UInt8>

    /// Logical counts only; an empty sieve still allocates one physical byte.
    struct StorageLayout {
        let oddCount: Int

        var byteCount: Int {
            @inline(always) get {
                oddCount / 8 + (oddCount % 8 == 0 ? 0 : 1)
            }
        }
    }

    @inline(always)
    static func storageLayout(for limit: Int) -> StorageLayout {
        StorageLayout(oddCount: limit >= 3 ? (limit - 1) / 2 : 0)
    }

    init(limit: Int) {
        let layout = Self.storageLayout(for: limit)
        self.limit = limit
        oddCount = layout.oddCount
        byteCount = layout.byteCount
        // Empty sieves expose zero bytes but still need a valid allocation.
        // At 64-byte alignment every full chunk fits in one 64-byte cache line.
        let capacity = max(1, byteCount)
        storage = UnsafeMutableRawPointer
            .allocate(byteCount: capacity, alignment: 64)
            .bindMemory(to: UInt8.self, capacity: capacity)
        storage.initialize(repeating: 0, count: byteCount)
    }

    deinit {
        storage.deinitialize(count: byteCount)
        storage.deallocate()
    }

    func runSieve() {
        var p = 3

        // The bit of p * p. Consecutive odd squares differ by 4p + 4, so their bits by 2p + 2.
        var square = 3
        while square < oddCount {
            let candidate = (p - 3) / 2
            if storage[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {
                // Finish p², p² + 2p, … in ascending order before testing the next p.
                markMultiples(of: p, from: square)
            }
            square += 2 * p + 2
            p += 2
        }
    }

    /// Every odd factor in the range has a case, composites such as 9 included, so
    /// this is no list of primes. Only the sieve decides which cases run.
    private func markMultiples(of p: Int, from square: Int) {
        // Small factors stop at the last candidate. Larger ones also mark the padding in
        // the last byte, which enumeration ignores.
        let bits = byteCount << 3
        switch p {
        case 3: Small<3>.mark(storage, to: oddCount)
        case 5: Small<5>.mark(storage, to: oddCount)
        case 7: Small<7>.mark(storage, to: oddCount)
        case 9: Small<9>.mark(storage, to: oddCount)
        case 11: Small<11>.mark(storage, to: oddCount)
        case 13: Small<13>.mark(storage, to: oddCount)
        case 15: Small<15>.mark(storage, to: oddCount)
        case 17: Small<17>.mark(storage, to: oddCount)
        case 19: Small<19>.mark(storage, to: oddCount)
        case 21: Small<21>.mark(storage, to: oddCount)
        case 23: Small<23>.mark(storage, to: oddCount)
        case 25: Small<25>.mark(storage, to: oddCount)
        case 27: Small<27>.mark(storage, to: oddCount)
        case 29: Small<29>.mark(storage, to: oddCount)
        case 31: Small<31>.mark(storage, to: oddCount)
        case 33: Middle<33>.mark(storage, to: oddCount)
        case 35: Middle<35>.mark(storage, to: oddCount)
        case 37: Middle<37>.mark(storage, to: oddCount)
        case 39: Middle<39>.mark(storage, to: oddCount)
        case 41: Middle<41>.mark(storage, to: oddCount)
        case 43: Middle<43>.mark(storage, to: oddCount)
        case 45: Middle<45>.mark(storage, to: oddCount)
        case 47: Middle<47>.mark(storage, to: oddCount)
        case 49: Middle<49>.mark(storage, to: oddCount)
        case 51: Middle<51>.mark(storage, to: oddCount)
        case 53: Middle<53>.mark(storage, to: oddCount)
        case 55: Middle<55>.mark(storage, to: oddCount)
        case 57: Middle<57>.mark(storage, to: oddCount)
        case 59: Middle<59>.mark(storage, to: oddCount)
        case 61: Middle<61>.mark(storage, to: oddCount)
        case 63: Middle<63>.mark(storage, to: oddCount)
        #if arch(arm64)
        case 65: Spaced<65>.mark(storage, to: bits)
        case 67: Spaced<67>.mark(storage, to: bits)
        case 69: Spaced<69>.mark(storage, to: bits)
        case 71: Spaced<71>.mark(storage, to: bits)
        case 73: Spaced<73>.mark(storage, to: bits)
        case 75: Spaced<75>.mark(storage, to: bits)
        case 77: Spaced<77>.mark(storage, to: bits)
        case 79: Spaced<79>.mark(storage, to: bits)
        case 81: Spaced<81>.mark(storage, to: bits)
        case 83: Spaced<83>.mark(storage, to: bits)
        case 85: Spaced<85>.mark(storage, to: bits)
        case 87: Spaced<87>.mark(storage, to: bits)
        case 89: Spaced<89>.mark(storage, to: bits)
        case 91: Spaced<91>.mark(storage, to: bits)
        case 93: Spaced<93>.mark(storage, to: bits)
        case 95: Spaced<95>.mark(storage, to: bits)
        case 97: Spaced<97>.mark(storage, to: bits)
        case 99: Spaced<99>.mark(storage, to: bits)
        case 101: Spaced<101>.mark(storage, to: bits)
        case 103: Spaced<103>.mark(storage, to: bits)
        case 105: Spaced<105>.mark(storage, to: bits)
        case 107: Spaced<107>.mark(storage, to: bits)
        case 109: Spaced<109>.mark(storage, to: bits)
        case 111: Spaced<111>.mark(storage, to: bits)
        case 113: Spaced<113>.mark(storage, to: bits)
        case 115: Spaced<115>.mark(storage, to: bits)
        case 117: Spaced<117>.mark(storage, to: bits)
        case 119: Spaced<119>.mark(storage, to: bits)
        case 121: Spaced<121>.mark(storage, to: bits)
        case 123: Spaced<123>.mark(storage, to: bits)
        case 125: Spaced<125>.mark(storage, to: bits)
        case 127: Spaced<127>.mark(storage, to: bits)
        case 129: Spaced<129>.mark(storage, to: bits)
        case 131: Spaced<131>.mark(storage, to: bits)
        case 133: Spaced<133>.mark(storage, to: bits)
        case 135: Spaced<135>.mark(storage, to: bits)
        case 137: Spaced<137>.mark(storage, to: bits)
        case 139: Spaced<139>.mark(storage, to: bits)
        case 141: Spaced<141>.mark(storage, to: bits)
        case 143: Spaced<143>.mark(storage, to: bits)
        case 145: Spaced<145>.mark(storage, to: bits)
        case 147: Spaced<147>.mark(storage, to: bits)
        case 149: Spaced<149>.mark(storage, to: bits)
        case 151: Spaced<151>.mark(storage, to: bits)
        case 153: Spaced<153>.mark(storage, to: bits)
        case 155: Spaced<155>.mark(storage, to: bits)
        case 157: Spaced<157>.mark(storage, to: bits)
        case 159: Spaced<159>.mark(storage, to: bits)
        case 161: Spaced<161>.mark(storage, to: bits)
        case 163: Spaced<163>.mark(storage, to: bits)
        case 165: Spaced<165>.mark(storage, to: bits)
        case 167: Spaced<167>.mark(storage, to: bits)
        case 169: Spaced<169>.mark(storage, to: bits)
        case 171: Spaced<171>.mark(storage, to: bits)
        case 173: Spaced<173>.mark(storage, to: bits)
        case 175: Spaced<175>.mark(storage, to: bits)
        case 177: Spaced<177>.mark(storage, to: bits)
        case 179: Spaced<179>.mark(storage, to: bits)
        case 181: Spaced<181>.mark(storage, to: bits)
        case 183: Spaced<183>.mark(storage, to: bits)
        case 185: Spaced<185>.mark(storage, to: bits)
        case 187: Spaced<187>.mark(storage, to: bits)
        case 189: Spaced<189>.mark(storage, to: bits)
        case 191: Spaced<191>.mark(storage, to: bits)
        case 193: Spaced<193>.mark(storage, to: bits)
        case 195: Spaced<195>.mark(storage, to: bits)
        case 197: Spaced<197>.mark(storage, to: bits)
        case 199: Spaced<199>.mark(storage, to: bits)
        case 201: Spaced<201>.mark(storage, to: bits)
        case 203: Spaced<203>.mark(storage, to: bits)
        case 205: Spaced<205>.mark(storage, to: bits)
        case 207: Spaced<207>.mark(storage, to: bits)
        case 209: Spaced<209>.mark(storage, to: bits)
        case 211: Spaced<211>.mark(storage, to: bits)
        case 213: Spaced<213>.mark(storage, to: bits)
        case 215: Spaced<215>.mark(storage, to: bits)
        case 217: Spaced<217>.mark(storage, to: bits)
        case 219: Spaced<219>.mark(storage, to: bits)
        case 221: Spaced<221>.mark(storage, to: bits)
        case 223: Spaced<223>.mark(storage, to: bits)
        case 225: Spaced<225>.mark(storage, to: bits)
        case 227: Spaced<227>.mark(storage, to: bits)
        case 229: Spaced<229>.mark(storage, to: bits)
        case 231: Spaced<231>.mark(storage, to: bits)
        case 233: Spaced<233>.mark(storage, to: bits)
        case 235: Spaced<235>.mark(storage, to: bits)
        case 237: Spaced<237>.mark(storage, to: bits)
        case 239: Spaced<239>.mark(storage, to: bits)
        case 241: Spaced<241>.mark(storage, to: bits)
        case 243: Spaced<243>.mark(storage, to: bits)
        case 245: Spaced<245>.mark(storage, to: bits)
        case 247: Spaced<247>.mark(storage, to: bits)
        case 249: Spaced<249>.mark(storage, to: bits)
        case 251: Spaced<251>.mark(storage, to: bits)
        case 253: Spaced<253>.mark(storage, to: bits)
        case 255: Spaced<255>.mark(storage, to: bits)
        case 257: Spaced<257>.mark(storage, to: bits)
        case 259: Spaced<259>.mark(storage, to: bits)
        case 261: Spaced<261>.mark(storage, to: bits)
        case 263: Spaced<263>.mark(storage, to: bits)
        case 265: Spaced<265>.mark(storage, to: bits)
        case 267: Spaced<267>.mark(storage, to: bits)
        case 269: Spaced<269>.mark(storage, to: bits)
        case 271: Spaced<271>.mark(storage, to: bits)
        case 273: Spaced<273>.mark(storage, to: bits)
        case 275: Spaced<275>.mark(storage, to: bits)
        case 277: Spaced<277>.mark(storage, to: bits)
        case 279: Spaced<279>.mark(storage, to: bits)
        case 281: Spaced<281>.mark(storage, to: bits)
        case 283: Spaced<283>.mark(storage, to: bits)
        case 285: Spaced<285>.mark(storage, to: bits)
        case 287: Spaced<287>.mark(storage, to: bits)
        case 289: Spaced<289>.mark(storage, to: bits)
        case 291: Spaced<291>.mark(storage, to: bits)
        case 293: Spaced<293>.mark(storage, to: bits)
        case 295: Spaced<295>.mark(storage, to: bits)
        case 297: Spaced<297>.mark(storage, to: bits)
        case 299: Spaced<299>.mark(storage, to: bits)
        case 301: Spaced<301>.mark(storage, to: bits)
        case 303: Spaced<303>.mark(storage, to: bits)
        case 305: Spaced<305>.mark(storage, to: bits)
        case 307: Spaced<307>.mark(storage, to: bits)
        case 309: Spaced<309>.mark(storage, to: bits)
        case 311: Spaced<311>.mark(storage, to: bits)
        case 313: Spaced<313>.mark(storage, to: bits)
        case 315: Spaced<315>.mark(storage, to: bits)
        case 317: Spaced<317>.mark(storage, to: bits)
        case 319: Spaced<319>.mark(storage, to: bits)
        case 321: Spaced<321>.mark(storage, to: bits)
        case 323: Spaced<323>.mark(storage, to: bits)
        case 325: Spaced<325>.mark(storage, to: bits)
        case 327: Spaced<327>.mark(storage, to: bits)
        case 329: Spaced<329>.mark(storage, to: bits)
        case 331: Spaced<331>.mark(storage, to: bits)
        case 333: Spaced<333>.mark(storage, to: bits)
        case 335: Spaced<335>.mark(storage, to: bits)
        case 337: Spaced<337>.mark(storage, to: bits)
        case 339: Spaced<339>.mark(storage, to: bits)
        case 341: Spaced<341>.mark(storage, to: bits)
        case 343: Spaced<343>.mark(storage, to: bits)
        case 345: Spaced<345>.mark(storage, to: bits)
        case 347: Spaced<347>.mark(storage, to: bits)
        case 349: Spaced<349>.mark(storage, to: bits)
        case 351: Spaced<351>.mark(storage, to: bits)
        case 353: Spaced<353>.mark(storage, to: bits)
        case 355: Spaced<355>.mark(storage, to: bits)
        case 357: Spaced<357>.mark(storage, to: bits)
        case 359: Spaced<359>.mark(storage, to: bits)
        case 361: Spaced<361>.mark(storage, to: bits)
        case 363: Spaced<363>.mark(storage, to: bits)
        case 365: Spaced<365>.mark(storage, to: bits)
        case 367: Spaced<367>.mark(storage, to: bits)
        case 369: Spaced<369>.mark(storage, to: bits)
        case 371: Spaced<371>.mark(storage, to: bits)
        case 373: Spaced<373>.mark(storage, to: bits)
        case 375: Spaced<375>.mark(storage, to: bits)
        case 377: Spaced<377>.mark(storage, to: bits)
        case 379: Spaced<379>.mark(storage, to: bits)
        case 381: Spaced<381>.mark(storage, to: bits)
        case 383: Spaced<383>.mark(storage, to: bits)
        case 385: Spaced<385>.mark(storage, to: bits)
        case 387: Spaced<387>.mark(storage, to: bits)
        case 389: Spaced<389>.mark(storage, to: bits)
        case 391: Spaced<391>.mark(storage, to: bits)
        case 393: Spaced<393>.mark(storage, to: bits)
        case 395: Spaced<395>.mark(storage, to: bits)
        case 397: Spaced<397>.mark(storage, to: bits)
        case 399: Spaced<399>.mark(storage, to: bits)
        case 401: Spaced<401>.mark(storage, to: bits)
        case 403: Spaced<403>.mark(storage, to: bits)
        case 405: Spaced<405>.mark(storage, to: bits)
        case 407: Spaced<407>.mark(storage, to: bits)
        case 409: Spaced<409>.mark(storage, to: bits)
        case 411: Spaced<411>.mark(storage, to: bits)
        case 413: Spaced<413>.mark(storage, to: bits)
        case 415: Spaced<415>.mark(storage, to: bits)
        case 417: Spaced<417>.mark(storage, to: bits)
        case 419: Spaced<419>.mark(storage, to: bits)
        case 421: Spaced<421>.mark(storage, to: bits)
        case 423: Spaced<423>.mark(storage, to: bits)
        case 425: Spaced<425>.mark(storage, to: bits)
        case 427: Spaced<427>.mark(storage, to: bits)
        case 429: Spaced<429>.mark(storage, to: bits)
        case 431: Spaced<431>.mark(storage, to: bits)
        case 433: Spaced<433>.mark(storage, to: bits)
        case 435: Spaced<435>.mark(storage, to: bits)
        case 437: Spaced<437>.mark(storage, to: bits)
        case 439: Spaced<439>.mark(storage, to: bits)
        case 441: Spaced<441>.mark(storage, to: bits)
        case 443: Spaced<443>.mark(storage, to: bits)
        case 445: Spaced<445>.mark(storage, to: bits)
        case 447: Spaced<447>.mark(storage, to: bits)
        case 449: Spaced<449>.mark(storage, to: bits)
        case 451: Spaced<451>.mark(storage, to: bits)
        case 453: Spaced<453>.mark(storage, to: bits)
        case 455: Spaced<455>.mark(storage, to: bits)
        case 457: Spaced<457>.mark(storage, to: bits)
        case 459: Spaced<459>.mark(storage, to: bits)
        case 461: Spaced<461>.mark(storage, to: bits)
        case 463: Spaced<463>.mark(storage, to: bits)
        case 465: Spaced<465>.mark(storage, to: bits)
        case 467: Spaced<467>.mark(storage, to: bits)
        case 469: Spaced<469>.mark(storage, to: bits)
        case 471: Spaced<471>.mark(storage, to: bits)
        case 473: Spaced<473>.mark(storage, to: bits)
        case 475: Spaced<475>.mark(storage, to: bits)
        case 477: Spaced<477>.mark(storage, to: bits)
        case 479: Spaced<479>.mark(storage, to: bits)
        case 481: Spaced<481>.mark(storage, to: bits)
        case 483: Spaced<483>.mark(storage, to: bits)
        case 485: Spaced<485>.mark(storage, to: bits)
        case 487: Spaced<487>.mark(storage, to: bits)
        case 489: Spaced<489>.mark(storage, to: bits)
        case 491: Spaced<491>.mark(storage, to: bits)
        case 493: Spaced<493>.mark(storage, to: bits)
        case 495: Spaced<495>.mark(storage, to: bits)
        case 497: Spaced<497>.mark(storage, to: bits)
        case 499: Spaced<499>.mark(storage, to: bits)
        case 501: Spaced<501>.mark(storage, to: bits)
        case 503: Spaced<503>.mark(storage, to: bits)
        case 505: Spaced<505>.mark(storage, to: bits)
        case 507: Spaced<507>.mark(storage, to: bits)
        case 509: Spaced<509>.mark(storage, to: bits)
        case 511: Spaced<511>.mark(storage, to: bits)
        case 513: Spaced<513>.mark(storage, to: bits)
        case 515: Spaced<515>.mark(storage, to: bits)
        case 517: Spaced<517>.mark(storage, to: bits)
        case 519: Spaced<519>.mark(storage, to: bits)
        case 521: Spaced<521>.mark(storage, to: bits)
        case 523: Spaced<523>.mark(storage, to: bits)
        case 525: Spaced<525>.mark(storage, to: bits)
        case 527: Spaced<527>.mark(storage, to: bits)
        case 529: Spaced<529>.mark(storage, to: bits)
        case 531: Spaced<531>.mark(storage, to: bits)
        case 533: Spaced<533>.mark(storage, to: bits)
        case 535: Spaced<535>.mark(storage, to: bits)
        case 537: Spaced<537>.mark(storage, to: bits)
        case 539: Spaced<539>.mark(storage, to: bits)
        case 541: Spaced<541>.mark(storage, to: bits)
        case 543: Spaced<543>.mark(storage, to: bits)
        case 545: Spaced<545>.mark(storage, to: bits)
        case 547: Spaced<547>.mark(storage, to: bits)
        case 549: Spaced<549>.mark(storage, to: bits)
        case 551: Spaced<551>.mark(storage, to: bits)
        case 553: Spaced<553>.mark(storage, to: bits)
        case 555: Spaced<555>.mark(storage, to: bits)
        case 557: Spaced<557>.mark(storage, to: bits)
        case 559: Spaced<559>.mark(storage, to: bits)
        case 561: Spaced<561>.mark(storage, to: bits)
        case 563: Spaced<563>.mark(storage, to: bits)
        case 565: Spaced<565>.mark(storage, to: bits)
        case 567: Spaced<567>.mark(storage, to: bits)
        case 569: Spaced<569>.mark(storage, to: bits)
        case 571: Spaced<571>.mark(storage, to: bits)
        case 573: Spaced<573>.mark(storage, to: bits)
        case 575: Spaced<575>.mark(storage, to: bits)
        case 577: Spaced<577>.mark(storage, to: bits)
        case 579: Spaced<579>.mark(storage, to: bits)
        case 581: Spaced<581>.mark(storage, to: bits)
        case 583: Spaced<583>.mark(storage, to: bits)
        case 585: Spaced<585>.mark(storage, to: bits)
        case 587: Spaced<587>.mark(storage, to: bits)
        case 589: Spaced<589>.mark(storage, to: bits)
        case 591: Spaced<591>.mark(storage, to: bits)
        case 593: Spaced<593>.mark(storage, to: bits)
        case 595: Spaced<595>.mark(storage, to: bits)
        case 597: Spaced<597>.mark(storage, to: bits)
        case 599: Spaced<599>.mark(storage, to: bits)
        case 601: Spaced<601>.mark(storage, to: bits)
        case 603: Spaced<603>.mark(storage, to: bits)
        case 605: Spaced<605>.mark(storage, to: bits)
        case 607: Spaced<607>.mark(storage, to: bits)
        case 609: Spaced<609>.mark(storage, to: bits)
        case 611: Spaced<611>.mark(storage, to: bits)
        case 613: Spaced<613>.mark(storage, to: bits)
        case 615: Spaced<615>.mark(storage, to: bits)
        case 617: Spaced<617>.mark(storage, to: bits)
        case 619: Spaced<619>.mark(storage, to: bits)
        case 621: Spaced<621>.mark(storage, to: bits)
        case 623: Spaced<623>.mark(storage, to: bits)
        case 625: Spaced<625>.mark(storage, to: bits)
        case 627: Spaced<627>.mark(storage, to: bits)
        case 629: Spaced<629>.mark(storage, to: bits)
        case 631: Spaced<631>.mark(storage, to: bits)
        case 633: Spaced<633>.mark(storage, to: bits)
        case 635: Spaced<635>.mark(storage, to: bits)
        case 637: Spaced<637>.mark(storage, to: bits)
        case 639: Spaced<639>.mark(storage, to: bits)
        case 641: Spaced<641>.mark(storage, to: bits)
        case 643: Spaced<643>.mark(storage, to: bits)
        case 645: Spaced<645>.mark(storage, to: bits)
        case 647: Spaced<647>.mark(storage, to: bits)
        case 649: Spaced<649>.mark(storage, to: bits)
        case 651: Spaced<651>.mark(storage, to: bits)
        case 653: Spaced<653>.mark(storage, to: bits)
        case 655: Spaced<655>.mark(storage, to: bits)
        case 657: Spaced<657>.mark(storage, to: bits)
        case 659: Spaced<659>.mark(storage, to: bits)
        case 661: Spaced<661>.mark(storage, to: bits)
        case 663: Spaced<663>.mark(storage, to: bits)
        case 665: Spaced<665>.mark(storage, to: bits)
        case 667: Spaced<667>.mark(storage, to: bits)
        case 669: Spaced<669>.mark(storage, to: bits)
        case 671: Spaced<671>.mark(storage, to: bits)
        case 673: Spaced<673>.mark(storage, to: bits)
        case 675: Spaced<675>.mark(storage, to: bits)
        case 677: Spaced<677>.mark(storage, to: bits)
        case 679: Spaced<679>.mark(storage, to: bits)
        case 681: Spaced<681>.mark(storage, to: bits)
        case 683: Spaced<683>.mark(storage, to: bits)
        case 685: Spaced<685>.mark(storage, to: bits)
        case 687: Spaced<687>.mark(storage, to: bits)
        case 689: Spaced<689>.mark(storage, to: bits)
        case 691: Spaced<691>.mark(storage, to: bits)
        case 693: Spaced<693>.mark(storage, to: bits)
        case 695: Spaced<695>.mark(storage, to: bits)
        case 697: Spaced<697>.mark(storage, to: bits)
        case 699: Spaced<699>.mark(storage, to: bits)
        case 701: Spaced<701>.mark(storage, to: bits)
        case 703: Spaced<703>.mark(storage, to: bits)
        case 705: Spaced<705>.mark(storage, to: bits)
        case 707: Spaced<707>.mark(storage, to: bits)
        case 709: Spaced<709>.mark(storage, to: bits)
        case 711: Spaced<711>.mark(storage, to: bits)
        case 713: Spaced<713>.mark(storage, to: bits)
        case 715: Spaced<715>.mark(storage, to: bits)
        case 717: Spaced<717>.mark(storage, to: bits)
        case 719: Spaced<719>.mark(storage, to: bits)
        case 721: Spaced<721>.mark(storage, to: bits)
        case 723: Spaced<723>.mark(storage, to: bits)
        case 725: Spaced<725>.mark(storage, to: bits)
        case 727: Spaced<727>.mark(storage, to: bits)
        case 729: Spaced<729>.mark(storage, to: bits)
        case 731: Spaced<731>.mark(storage, to: bits)
        case 733: Spaced<733>.mark(storage, to: bits)
        case 735: Spaced<735>.mark(storage, to: bits)
        case 737: Spaced<737>.mark(storage, to: bits)
        case 739: Spaced<739>.mark(storage, to: bits)
        case 741: Spaced<741>.mark(storage, to: bits)
        case 743: Spaced<743>.mark(storage, to: bits)
        case 745: Spaced<745>.mark(storage, to: bits)
        case 747: Spaced<747>.mark(storage, to: bits)
        case 749: Spaced<749>.mark(storage, to: bits)
        case 751: Spaced<751>.mark(storage, to: bits)
        case 753: Spaced<753>.mark(storage, to: bits)
        case 755: Spaced<755>.mark(storage, to: bits)
        case 757: Spaced<757>.mark(storage, to: bits)
        case 759: Spaced<759>.mark(storage, to: bits)
        case 761: Spaced<761>.mark(storage, to: bits)
        case 763: Spaced<763>.mark(storage, to: bits)
        case 765: Spaced<765>.mark(storage, to: bits)
        case 767: Spaced<767>.mark(storage, to: bits)
        case 769: Spaced<769>.mark(storage, to: bits)
        case 771: Spaced<771>.mark(storage, to: bits)
        case 773: Spaced<773>.mark(storage, to: bits)
        case 775: Spaced<775>.mark(storage, to: bits)
        case 777: Spaced<777>.mark(storage, to: bits)
        case 779: Spaced<779>.mark(storage, to: bits)
        case 781: Spaced<781>.mark(storage, to: bits)
        case 783: Spaced<783>.mark(storage, to: bits)
        case 785: Spaced<785>.mark(storage, to: bits)
        case 787: Spaced<787>.mark(storage, to: bits)
        case 789: Spaced<789>.mark(storage, to: bits)
        case 791: Spaced<791>.mark(storage, to: bits)
        case 793: Spaced<793>.mark(storage, to: bits)
        case 795: Spaced<795>.mark(storage, to: bits)
        case 797: Spaced<797>.mark(storage, to: bits)
        case 799: Spaced<799>.mark(storage, to: bits)
        case 801: Spaced<801>.mark(storage, to: bits)
        case 803: Spaced<803>.mark(storage, to: bits)
        case 805: Spaced<805>.mark(storage, to: bits)
        case 807: Spaced<807>.mark(storage, to: bits)
        case 809: Spaced<809>.mark(storage, to: bits)
        case 811: Spaced<811>.mark(storage, to: bits)
        case 813: Spaced<813>.mark(storage, to: bits)
        case 815: Spaced<815>.mark(storage, to: bits)
        case 817: Spaced<817>.mark(storage, to: bits)
        case 819: Spaced<819>.mark(storage, to: bits)
        case 821: Spaced<821>.mark(storage, to: bits)
        case 823: Spaced<823>.mark(storage, to: bits)
        case 825: Spaced<825>.mark(storage, to: bits)
        case 827: Spaced<827>.mark(storage, to: bits)
        case 829: Spaced<829>.mark(storage, to: bits)
        case 831: Spaced<831>.mark(storage, to: bits)
        case 833: Spaced<833>.mark(storage, to: bits)
        case 835: Spaced<835>.mark(storage, to: bits)
        case 837: Spaced<837>.mark(storage, to: bits)
        case 839: Spaced<839>.mark(storage, to: bits)
        case 841: Spaced<841>.mark(storage, to: bits)
        case 843: Spaced<843>.mark(storage, to: bits)
        case 845: Spaced<845>.mark(storage, to: bits)
        case 847: Spaced<847>.mark(storage, to: bits)
        case 849: Spaced<849>.mark(storage, to: bits)
        case 851: Spaced<851>.mark(storage, to: bits)
        case 853: Spaced<853>.mark(storage, to: bits)
        case 855: Spaced<855>.mark(storage, to: bits)
        case 857: Spaced<857>.mark(storage, to: bits)
        case 859: Spaced<859>.mark(storage, to: bits)
        case 861: Spaced<861>.mark(storage, to: bits)
        case 863: Spaced<863>.mark(storage, to: bits)
        case 865: Spaced<865>.mark(storage, to: bits)
        case 867: Spaced<867>.mark(storage, to: bits)
        case 869: Spaced<869>.mark(storage, to: bits)
        case 871: Spaced<871>.mark(storage, to: bits)
        case 873: Spaced<873>.mark(storage, to: bits)
        case 875: Spaced<875>.mark(storage, to: bits)
        case 877: Spaced<877>.mark(storage, to: bits)
        case 879: Spaced<879>.mark(storage, to: bits)
        case 881: Spaced<881>.mark(storage, to: bits)
        case 883: Spaced<883>.mark(storage, to: bits)
        case 885: Spaced<885>.mark(storage, to: bits)
        case 887: Spaced<887>.mark(storage, to: bits)
        case 889: Spaced<889>.mark(storage, to: bits)
        case 891: Spaced<891>.mark(storage, to: bits)
        case 893: Spaced<893>.mark(storage, to: bits)
        case 895: Spaced<895>.mark(storage, to: bits)
        case 897: Spaced<897>.mark(storage, to: bits)
        case 899: Spaced<899>.mark(storage, to: bits)
        case 901: Spaced<901>.mark(storage, to: bits)
        case 903: Spaced<903>.mark(storage, to: bits)
        case 905: Spaced<905>.mark(storage, to: bits)
        case 907: Spaced<907>.mark(storage, to: bits)
        case 909: Spaced<909>.mark(storage, to: bits)
        case 911: Spaced<911>.mark(storage, to: bits)
        case 913: Spaced<913>.mark(storage, to: bits)
        case 915: Spaced<915>.mark(storage, to: bits)
        case 917: Spaced<917>.mark(storage, to: bits)
        case 919: Spaced<919>.mark(storage, to: bits)
        case 921: Spaced<921>.mark(storage, to: bits)
        case 923: Spaced<923>.mark(storage, to: bits)
        case 925: Spaced<925>.mark(storage, to: bits)
        case 927: Spaced<927>.mark(storage, to: bits)
        case 929: Spaced<929>.mark(storage, to: bits)
        case 931: Spaced<931>.mark(storage, to: bits)
        case 933: Spaced<933>.mark(storage, to: bits)
        case 935: Spaced<935>.mark(storage, to: bits)
        case 937: Spaced<937>.mark(storage, to: bits)
        case 939: Spaced<939>.mark(storage, to: bits)
        case 941: Spaced<941>.mark(storage, to: bits)
        case 943: Spaced<943>.mark(storage, to: bits)
        case 945: Spaced<945>.mark(storage, to: bits)
        case 947: Spaced<947>.mark(storage, to: bits)
        case 949: Spaced<949>.mark(storage, to: bits)
        case 951: Spaced<951>.mark(storage, to: bits)
        case 953: Spaced<953>.mark(storage, to: bits)
        case 955: Spaced<955>.mark(storage, to: bits)
        case 957: Spaced<957>.mark(storage, to: bits)
        case 959: Spaced<959>.mark(storage, to: bits)
        case 961: Spaced<961>.mark(storage, to: bits)
        case 963: Spaced<963>.mark(storage, to: bits)
        case 965: Spaced<965>.mark(storage, to: bits)
        case 967: Spaced<967>.mark(storage, to: bits)
        case 969: Spaced<969>.mark(storage, to: bits)
        case 971: Spaced<971>.mark(storage, to: bits)
        case 973: Spaced<973>.mark(storage, to: bits)
        case 975: Spaced<975>.mark(storage, to: bits)
        case 977: Spaced<977>.mark(storage, to: bits)
        case 979: Spaced<979>.mark(storage, to: bits)
        case 981: Spaced<981>.mark(storage, to: bits)
        case 983: Spaced<983>.mark(storage, to: bits)
        case 985: Spaced<985>.mark(storage, to: bits)
        case 987: Spaced<987>.mark(storage, to: bits)
        case 989: Spaced<989>.mark(storage, to: bits)
        case 991: Spaced<991>.mark(storage, to: bits)
        case 993: Spaced<993>.mark(storage, to: bits)
        case 995: Spaced<995>.mark(storage, to: bits)
        case 997: Spaced<997>.mark(storage, to: bits)
        #else
        case 65: Large<65>.mark(storage, to: bits)
        case 67: Large<67>.mark(storage, to: bits)
        case 69: Large<69>.mark(storage, to: bits)
        case 71: Large<71>.mark(storage, to: bits)
        case 73: Large<73>.mark(storage, to: bits)
        case 75: Large<75>.mark(storage, to: bits)
        case 77: Large<77>.mark(storage, to: bits)
        case 79: Large<79>.mark(storage, to: bits)
        case 81: Large<81>.mark(storage, to: bits)
        case 83: Large<83>.mark(storage, to: bits)
        case 85: Large<85>.mark(storage, to: bits)
        case 87: Large<87>.mark(storage, to: bits)
        case 89: Large<89>.mark(storage, to: bits)
        case 91: Large<91>.mark(storage, to: bits)
        case 93: Large<93>.mark(storage, to: bits)
        case 95: Large<95>.mark(storage, to: bits)
        case 97: Large<97>.mark(storage, to: bits)
        case 99: Large<99>.mark(storage, to: bits)
        case 101: Large<101>.mark(storage, to: bits)
        case 103: Large<103>.mark(storage, to: bits)
        case 105: Large<105>.mark(storage, to: bits)
        case 107: Large<107>.mark(storage, to: bits)
        case 109: Large<109>.mark(storage, to: bits)
        case 111: Large<111>.mark(storage, to: bits)
        case 113: Large<113>.mark(storage, to: bits)
        case 115: Large<115>.mark(storage, to: bits)
        case 117: Large<117>.mark(storage, to: bits)
        case 119: Large<119>.mark(storage, to: bits)
        case 121: Large<121>.mark(storage, to: bits)
        case 123: Large<123>.mark(storage, to: bits)
        case 125: Large<125>.mark(storage, to: bits)
        case 127: Large<127>.mark(storage, to: bits)
        case 129: Wide<129>.mark(storage, to: bits)
        case 131: Wide<131>.mark(storage, to: bits)
        case 133: Wide<133>.mark(storage, to: bits)
        case 135: Wide<135>.mark(storage, to: bits)
        case 137: Wide<137>.mark(storage, to: bits)
        case 139: Wide<139>.mark(storage, to: bits)
        case 141: Wide<141>.mark(storage, to: bits)
        case 143: Wide<143>.mark(storage, to: bits)
        case 145: Wide<145>.mark(storage, to: bits)
        case 147: Wide<147>.mark(storage, to: bits)
        case 149: Wide<149>.mark(storage, to: bits)
        case 151: Wide<151>.mark(storage, to: bits)
        case 153: Wide<153>.mark(storage, to: bits)
        case 155: Wide<155>.mark(storage, to: bits)
        case 157: Wide<157>.mark(storage, to: bits)
        case 159: Wide<159>.mark(storage, to: bits)
        case 161: Wide<161>.mark(storage, to: bits)
        case 163: Wide<163>.mark(storage, to: bits)
        case 165: Wide<165>.mark(storage, to: bits)
        case 167: Wide<167>.mark(storage, to: bits)
        case 169: Wide<169>.mark(storage, to: bits)
        case 171: Wide<171>.mark(storage, to: bits)
        case 173: Wide<173>.mark(storage, to: bits)
        case 175: Wide<175>.mark(storage, to: bits)
        case 177: Wide<177>.mark(storage, to: bits)
        case 179: Wide<179>.mark(storage, to: bits)
        case 181: Wide<181>.mark(storage, to: bits)
        case 183: Wide<183>.mark(storage, to: bits)
        case 185: Wide<185>.mark(storage, to: bits)
        case 187: Wide<187>.mark(storage, to: bits)
        case 189: Wide<189>.mark(storage, to: bits)
        case 191: Wide<191>.mark(storage, to: bits)
        case 193: Wide<193>.mark(storage, to: bits)
        case 195: Wide<195>.mark(storage, to: bits)
        case 197: Wide<197>.mark(storage, to: bits)
        case 199: Wide<199>.mark(storage, to: bits)
        case 201: Wide<201>.mark(storage, to: bits)
        case 203: Wide<203>.mark(storage, to: bits)
        case 205: Wide<205>.mark(storage, to: bits)
        case 207: Wide<207>.mark(storage, to: bits)
        case 209: Wide<209>.mark(storage, to: bits)
        case 211: Wide<211>.mark(storage, to: bits)
        case 213: Wide<213>.mark(storage, to: bits)
        case 215: Wide<215>.mark(storage, to: bits)
        case 217: Wide<217>.mark(storage, to: bits)
        case 219: Wide<219>.mark(storage, to: bits)
        case 221: Wide<221>.mark(storage, to: bits)
        case 223: Wide<223>.mark(storage, to: bits)
        case 225: Wide<225>.mark(storage, to: bits)
        case 227: Wide<227>.mark(storage, to: bits)
        case 229: Wide<229>.mark(storage, to: bits)
        case 231: Wide<231>.mark(storage, to: bits)
        case 233: Wide<233>.mark(storage, to: bits)
        case 235: Wide<235>.mark(storage, to: bits)
        case 237: Wide<237>.mark(storage, to: bits)
        case 239: Wide<239>.mark(storage, to: bits)
        case 241: Wide<241>.mark(storage, to: bits)
        case 243: Wide<243>.mark(storage, to: bits)
        case 245: Wide<245>.mark(storage, to: bits)
        case 247: Wide<247>.mark(storage, to: bits)
        case 249: Wide<249>.mark(storage, to: bits)
        case 251: Wide<251>.mark(storage, to: bits)
        case 253: Wide<253>.mark(storage, to: bits)
        case 255: Wide<255>.mark(storage, to: bits)
        case 257: Fixed<257>.mark(storage, to: bits)
        case 259: Fixed<259>.mark(storage, to: bits)
        case 261: Fixed<261>.mark(storage, to: bits)
        case 263: Fixed<263>.mark(storage, to: bits)
        case 265: Fixed<265>.mark(storage, to: bits)
        case 267: Fixed<267>.mark(storage, to: bits)
        case 269: Fixed<269>.mark(storage, to: bits)
        case 271: Fixed<271>.mark(storage, to: bits)
        case 273: Fixed<273>.mark(storage, to: bits)
        case 275: Fixed<275>.mark(storage, to: bits)
        case 277: Fixed<277>.mark(storage, to: bits)
        case 279: Fixed<279>.mark(storage, to: bits)
        case 281: Fixed<281>.mark(storage, to: bits)
        case 283: Fixed<283>.mark(storage, to: bits)
        case 285: Fixed<285>.mark(storage, to: bits)
        case 287: Fixed<287>.mark(storage, to: bits)
        case 289: Fixed<289>.mark(storage, to: bits)
        case 291: Fixed<291>.mark(storage, to: bits)
        case 293: Fixed<293>.mark(storage, to: bits)
        case 295: Fixed<295>.mark(storage, to: bits)
        case 297: Fixed<297>.mark(storage, to: bits)
        case 299: Fixed<299>.mark(storage, to: bits)
        case 301: Fixed<301>.mark(storage, to: bits)
        case 303: Fixed<303>.mark(storage, to: bits)
        case 305: Fixed<305>.mark(storage, to: bits)
        case 307: Fixed<307>.mark(storage, to: bits)
        case 309: Fixed<309>.mark(storage, to: bits)
        case 311: Fixed<311>.mark(storage, to: bits)
        case 313: Fixed<313>.mark(storage, to: bits)
        case 315: Fixed<315>.mark(storage, to: bits)
        case 317: Fixed<317>.mark(storage, to: bits)
        case 319: Fixed<319>.mark(storage, to: bits)
        case 321: Fixed<321>.mark(storage, to: bits)
        case 323: Fixed<323>.mark(storage, to: bits)
        case 325: Fixed<325>.mark(storage, to: bits)
        case 327: Fixed<327>.mark(storage, to: bits)
        case 329: Fixed<329>.mark(storage, to: bits)
        case 331: Fixed<331>.mark(storage, to: bits)
        case 333: Fixed<333>.mark(storage, to: bits)
        case 335: Fixed<335>.mark(storage, to: bits)
        case 337: Fixed<337>.mark(storage, to: bits)
        case 339: Fixed<339>.mark(storage, to: bits)
        case 341: Fixed<341>.mark(storage, to: bits)
        case 343: Fixed<343>.mark(storage, to: bits)
        case 345: Fixed<345>.mark(storage, to: bits)
        case 347: Fixed<347>.mark(storage, to: bits)
        case 349: Fixed<349>.mark(storage, to: bits)
        case 351: Fixed<351>.mark(storage, to: bits)
        case 353: Fixed<353>.mark(storage, to: bits)
        case 355: Fixed<355>.mark(storage, to: bits)
        case 357: Fixed<357>.mark(storage, to: bits)
        case 359: Fixed<359>.mark(storage, to: bits)
        case 361: Fixed<361>.mark(storage, to: bits)
        case 363: Fixed<363>.mark(storage, to: bits)
        case 365: Fixed<365>.mark(storage, to: bits)
        case 367: Fixed<367>.mark(storage, to: bits)
        case 369: Fixed<369>.mark(storage, to: bits)
        case 371: Fixed<371>.mark(storage, to: bits)
        case 373: Fixed<373>.mark(storage, to: bits)
        case 375: Fixed<375>.mark(storage, to: bits)
        case 377: Fixed<377>.mark(storage, to: bits)
        case 379: Fixed<379>.mark(storage, to: bits)
        case 381: Fixed<381>.mark(storage, to: bits)
        case 383: Fixed<383>.mark(storage, to: bits)
        case 385: Fixed<385>.mark(storage, to: bits)
        case 387: Fixed<387>.mark(storage, to: bits)
        case 389: Fixed<389>.mark(storage, to: bits)
        case 391: Fixed<391>.mark(storage, to: bits)
        case 393: Fixed<393>.mark(storage, to: bits)
        case 395: Fixed<395>.mark(storage, to: bits)
        case 397: Fixed<397>.mark(storage, to: bits)
        case 399: Fixed<399>.mark(storage, to: bits)
        case 401: Fixed<401>.mark(storage, to: bits)
        case 403: Fixed<403>.mark(storage, to: bits)
        case 405: Fixed<405>.mark(storage, to: bits)
        case 407: Fixed<407>.mark(storage, to: bits)
        case 409: Fixed<409>.mark(storage, to: bits)
        case 411: Fixed<411>.mark(storage, to: bits)
        case 413: Fixed<413>.mark(storage, to: bits)
        case 415: Fixed<415>.mark(storage, to: bits)
        case 417: Fixed<417>.mark(storage, to: bits)
        case 419: Fixed<419>.mark(storage, to: bits)
        case 421: Fixed<421>.mark(storage, to: bits)
        case 423: Fixed<423>.mark(storage, to: bits)
        case 425: Fixed<425>.mark(storage, to: bits)
        case 427: Fixed<427>.mark(storage, to: bits)
        case 429: Fixed<429>.mark(storage, to: bits)
        case 431: Fixed<431>.mark(storage, to: bits)
        case 433: Fixed<433>.mark(storage, to: bits)
        case 435: Fixed<435>.mark(storage, to: bits)
        case 437: Fixed<437>.mark(storage, to: bits)
        case 439: Fixed<439>.mark(storage, to: bits)
        case 441: Fixed<441>.mark(storage, to: bits)
        case 443: Fixed<443>.mark(storage, to: bits)
        case 445: Fixed<445>.mark(storage, to: bits)
        case 447: Fixed<447>.mark(storage, to: bits)
        case 449: Fixed<449>.mark(storage, to: bits)
        case 451: Fixed<451>.mark(storage, to: bits)
        case 453: Fixed<453>.mark(storage, to: bits)
        case 455: Fixed<455>.mark(storage, to: bits)
        case 457: Fixed<457>.mark(storage, to: bits)
        case 459: Fixed<459>.mark(storage, to: bits)
        case 461: Fixed<461>.mark(storage, to: bits)
        case 463: Fixed<463>.mark(storage, to: bits)
        case 465: Fixed<465>.mark(storage, to: bits)
        case 467: Fixed<467>.mark(storage, to: bits)
        case 469: Fixed<469>.mark(storage, to: bits)
        case 471: Fixed<471>.mark(storage, to: bits)
        case 473: Fixed<473>.mark(storage, to: bits)
        case 475: Fixed<475>.mark(storage, to: bits)
        case 477: Fixed<477>.mark(storage, to: bits)
        case 479: Fixed<479>.mark(storage, to: bits)
        case 481: Fixed<481>.mark(storage, to: bits)
        case 483: Fixed<483>.mark(storage, to: bits)
        case 485: Fixed<485>.mark(storage, to: bits)
        case 487: Fixed<487>.mark(storage, to: bits)
        case 489: Fixed<489>.mark(storage, to: bits)
        case 491: Fixed<491>.mark(storage, to: bits)
        case 493: Fixed<493>.mark(storage, to: bits)
        case 495: Fixed<495>.mark(storage, to: bits)
        case 497: Fixed<497>.mark(storage, to: bits)
        case 499: Fixed<499>.mark(storage, to: bits)
        case 501: Fixed<501>.mark(storage, to: bits)
        case 503: Fixed<503>.mark(storage, to: bits)
        case 505: Fixed<505>.mark(storage, to: bits)
        case 507: Fixed<507>.mark(storage, to: bits)
        case 509: Fixed<509>.mark(storage, to: bits)
        case 511: Fixed<511>.mark(storage, to: bits)
        case 513: Fixed<513>.mark(storage, to: bits)
        case 515: Fixed<515>.mark(storage, to: bits)
        case 517: Fixed<517>.mark(storage, to: bits)
        case 519: Fixed<519>.mark(storage, to: bits)
        case 521: Fixed<521>.mark(storage, to: bits)
        case 523: Fixed<523>.mark(storage, to: bits)
        case 525: Fixed<525>.mark(storage, to: bits)
        case 527: Fixed<527>.mark(storage, to: bits)
        case 529: Fixed<529>.mark(storage, to: bits)
        case 531: Fixed<531>.mark(storage, to: bits)
        case 533: Fixed<533>.mark(storage, to: bits)
        case 535: Fixed<535>.mark(storage, to: bits)
        case 537: Fixed<537>.mark(storage, to: bits)
        case 539: Fixed<539>.mark(storage, to: bits)
        case 541: Fixed<541>.mark(storage, to: bits)
        case 543: Fixed<543>.mark(storage, to: bits)
        case 545: Fixed<545>.mark(storage, to: bits)
        case 547: Fixed<547>.mark(storage, to: bits)
        case 549: Fixed<549>.mark(storage, to: bits)
        case 551: Fixed<551>.mark(storage, to: bits)
        case 553: Fixed<553>.mark(storage, to: bits)
        case 555: Fixed<555>.mark(storage, to: bits)
        case 557: Fixed<557>.mark(storage, to: bits)
        case 559: Fixed<559>.mark(storage, to: bits)
        case 561: Fixed<561>.mark(storage, to: bits)
        case 563: Fixed<563>.mark(storage, to: bits)
        case 565: Fixed<565>.mark(storage, to: bits)
        case 567: Fixed<567>.mark(storage, to: bits)
        case 569: Fixed<569>.mark(storage, to: bits)
        case 571: Fixed<571>.mark(storage, to: bits)
        case 573: Fixed<573>.mark(storage, to: bits)
        case 575: Fixed<575>.mark(storage, to: bits)
        case 577: Fixed<577>.mark(storage, to: bits)
        case 579: Fixed<579>.mark(storage, to: bits)
        case 581: Fixed<581>.mark(storage, to: bits)
        case 583: Fixed<583>.mark(storage, to: bits)
        case 585: Fixed<585>.mark(storage, to: bits)
        case 587: Fixed<587>.mark(storage, to: bits)
        case 589: Fixed<589>.mark(storage, to: bits)
        case 591: Fixed<591>.mark(storage, to: bits)
        case 593: Fixed<593>.mark(storage, to: bits)
        case 595: Fixed<595>.mark(storage, to: bits)
        case 597: Fixed<597>.mark(storage, to: bits)
        case 599: Fixed<599>.mark(storage, to: bits)
        case 601: Fixed<601>.mark(storage, to: bits)
        case 603: Fixed<603>.mark(storage, to: bits)
        case 605: Fixed<605>.mark(storage, to: bits)
        case 607: Fixed<607>.mark(storage, to: bits)
        case 609: Fixed<609>.mark(storage, to: bits)
        case 611: Fixed<611>.mark(storage, to: bits)
        case 613: Fixed<613>.mark(storage, to: bits)
        case 615: Fixed<615>.mark(storage, to: bits)
        case 617: Fixed<617>.mark(storage, to: bits)
        case 619: Fixed<619>.mark(storage, to: bits)
        case 621: Fixed<621>.mark(storage, to: bits)
        case 623: Fixed<623>.mark(storage, to: bits)
        case 625: Fixed<625>.mark(storage, to: bits)
        case 627: Fixed<627>.mark(storage, to: bits)
        case 629: Fixed<629>.mark(storage, to: bits)
        case 631: Fixed<631>.mark(storage, to: bits)
        case 633: Fixed<633>.mark(storage, to: bits)
        case 635: Fixed<635>.mark(storage, to: bits)
        case 637: Fixed<637>.mark(storage, to: bits)
        case 639: Fixed<639>.mark(storage, to: bits)
        case 641: Fixed<641>.mark(storage, to: bits)
        case 643: Fixed<643>.mark(storage, to: bits)
        case 645: Fixed<645>.mark(storage, to: bits)
        case 647: Fixed<647>.mark(storage, to: bits)
        case 649: Fixed<649>.mark(storage, to: bits)
        case 651: Fixed<651>.mark(storage, to: bits)
        case 653: Fixed<653>.mark(storage, to: bits)
        case 655: Fixed<655>.mark(storage, to: bits)
        case 657: Fixed<657>.mark(storage, to: bits)
        case 659: Fixed<659>.mark(storage, to: bits)
        case 661: Fixed<661>.mark(storage, to: bits)
        case 663: Fixed<663>.mark(storage, to: bits)
        case 665: Fixed<665>.mark(storage, to: bits)
        case 667: Fixed<667>.mark(storage, to: bits)
        case 669: Fixed<669>.mark(storage, to: bits)
        case 671: Fixed<671>.mark(storage, to: bits)
        case 673: Fixed<673>.mark(storage, to: bits)
        case 675: Fixed<675>.mark(storage, to: bits)
        case 677: Fixed<677>.mark(storage, to: bits)
        case 679: Fixed<679>.mark(storage, to: bits)
        case 681: Fixed<681>.mark(storage, to: bits)
        case 683: Fixed<683>.mark(storage, to: bits)
        case 685: Fixed<685>.mark(storage, to: bits)
        case 687: Fixed<687>.mark(storage, to: bits)
        case 689: Fixed<689>.mark(storage, to: bits)
        case 691: Fixed<691>.mark(storage, to: bits)
        case 693: Fixed<693>.mark(storage, to: bits)
        case 695: Fixed<695>.mark(storage, to: bits)
        case 697: Fixed<697>.mark(storage, to: bits)
        case 699: Fixed<699>.mark(storage, to: bits)
        case 701: Fixed<701>.mark(storage, to: bits)
        case 703: Fixed<703>.mark(storage, to: bits)
        case 705: Fixed<705>.mark(storage, to: bits)
        case 707: Fixed<707>.mark(storage, to: bits)
        case 709: Fixed<709>.mark(storage, to: bits)
        case 711: Fixed<711>.mark(storage, to: bits)
        case 713: Fixed<713>.mark(storage, to: bits)
        case 715: Fixed<715>.mark(storage, to: bits)
        case 717: Fixed<717>.mark(storage, to: bits)
        case 719: Fixed<719>.mark(storage, to: bits)
        case 721: Fixed<721>.mark(storage, to: bits)
        case 723: Fixed<723>.mark(storage, to: bits)
        case 725: Fixed<725>.mark(storage, to: bits)
        case 727: Fixed<727>.mark(storage, to: bits)
        case 729: Fixed<729>.mark(storage, to: bits)
        case 731: Fixed<731>.mark(storage, to: bits)
        case 733: Fixed<733>.mark(storage, to: bits)
        case 735: Fixed<735>.mark(storage, to: bits)
        case 737: Fixed<737>.mark(storage, to: bits)
        case 739: Fixed<739>.mark(storage, to: bits)
        case 741: Fixed<741>.mark(storage, to: bits)
        case 743: Fixed<743>.mark(storage, to: bits)
        case 745: Fixed<745>.mark(storage, to: bits)
        case 747: Fixed<747>.mark(storage, to: bits)
        case 749: Fixed<749>.mark(storage, to: bits)
        case 751: Fixed<751>.mark(storage, to: bits)
        case 753: Fixed<753>.mark(storage, to: bits)
        case 755: Fixed<755>.mark(storage, to: bits)
        case 757: Fixed<757>.mark(storage, to: bits)
        case 759: Fixed<759>.mark(storage, to: bits)
        case 761: Fixed<761>.mark(storage, to: bits)
        case 763: Fixed<763>.mark(storage, to: bits)
        case 765: Fixed<765>.mark(storage, to: bits)
        case 767: Fixed<767>.mark(storage, to: bits)
        case 769: Fixed<769>.mark(storage, to: bits)
        case 771: Fixed<771>.mark(storage, to: bits)
        case 773: Fixed<773>.mark(storage, to: bits)
        case 775: Fixed<775>.mark(storage, to: bits)
        case 777: Fixed<777>.mark(storage, to: bits)
        case 779: Fixed<779>.mark(storage, to: bits)
        case 781: Fixed<781>.mark(storage, to: bits)
        case 783: Fixed<783>.mark(storage, to: bits)
        case 785: Fixed<785>.mark(storage, to: bits)
        case 787: Fixed<787>.mark(storage, to: bits)
        case 789: Fixed<789>.mark(storage, to: bits)
        case 791: Fixed<791>.mark(storage, to: bits)
        case 793: Fixed<793>.mark(storage, to: bits)
        case 795: Fixed<795>.mark(storage, to: bits)
        case 797: Fixed<797>.mark(storage, to: bits)
        case 799: Fixed<799>.mark(storage, to: bits)
        case 801: Fixed<801>.mark(storage, to: bits)
        case 803: Fixed<803>.mark(storage, to: bits)
        case 805: Fixed<805>.mark(storage, to: bits)
        case 807: Fixed<807>.mark(storage, to: bits)
        case 809: Fixed<809>.mark(storage, to: bits)
        case 811: Fixed<811>.mark(storage, to: bits)
        case 813: Fixed<813>.mark(storage, to: bits)
        case 815: Fixed<815>.mark(storage, to: bits)
        case 817: Fixed<817>.mark(storage, to: bits)
        case 819: Fixed<819>.mark(storage, to: bits)
        case 821: Fixed<821>.mark(storage, to: bits)
        case 823: Fixed<823>.mark(storage, to: bits)
        case 825: Fixed<825>.mark(storage, to: bits)
        case 827: Fixed<827>.mark(storage, to: bits)
        case 829: Fixed<829>.mark(storage, to: bits)
        case 831: Fixed<831>.mark(storage, to: bits)
        case 833: Fixed<833>.mark(storage, to: bits)
        case 835: Fixed<835>.mark(storage, to: bits)
        case 837: Fixed<837>.mark(storage, to: bits)
        case 839: Fixed<839>.mark(storage, to: bits)
        case 841: Fixed<841>.mark(storage, to: bits)
        case 843: Fixed<843>.mark(storage, to: bits)
        case 845: Fixed<845>.mark(storage, to: bits)
        case 847: Fixed<847>.mark(storage, to: bits)
        case 849: Fixed<849>.mark(storage, to: bits)
        case 851: Fixed<851>.mark(storage, to: bits)
        case 853: Fixed<853>.mark(storage, to: bits)
        case 855: Fixed<855>.mark(storage, to: bits)
        case 857: Fixed<857>.mark(storage, to: bits)
        case 859: Fixed<859>.mark(storage, to: bits)
        case 861: Fixed<861>.mark(storage, to: bits)
        case 863: Fixed<863>.mark(storage, to: bits)
        case 865: Fixed<865>.mark(storage, to: bits)
        case 867: Fixed<867>.mark(storage, to: bits)
        case 869: Fixed<869>.mark(storage, to: bits)
        case 871: Fixed<871>.mark(storage, to: bits)
        case 873: Fixed<873>.mark(storage, to: bits)
        case 875: Fixed<875>.mark(storage, to: bits)
        case 877: Fixed<877>.mark(storage, to: bits)
        case 879: Fixed<879>.mark(storage, to: bits)
        case 881: Fixed<881>.mark(storage, to: bits)
        case 883: Fixed<883>.mark(storage, to: bits)
        case 885: Fixed<885>.mark(storage, to: bits)
        case 887: Fixed<887>.mark(storage, to: bits)
        case 889: Fixed<889>.mark(storage, to: bits)
        case 891: Fixed<891>.mark(storage, to: bits)
        case 893: Fixed<893>.mark(storage, to: bits)
        case 895: Fixed<895>.mark(storage, to: bits)
        case 897: Fixed<897>.mark(storage, to: bits)
        case 899: Fixed<899>.mark(storage, to: bits)
        case 901: Fixed<901>.mark(storage, to: bits)
        case 903: Fixed<903>.mark(storage, to: bits)
        case 905: Fixed<905>.mark(storage, to: bits)
        case 907: Fixed<907>.mark(storage, to: bits)
        case 909: Fixed<909>.mark(storage, to: bits)
        case 911: Fixed<911>.mark(storage, to: bits)
        case 913: Fixed<913>.mark(storage, to: bits)
        case 915: Fixed<915>.mark(storage, to: bits)
        case 917: Fixed<917>.mark(storage, to: bits)
        case 919: Fixed<919>.mark(storage, to: bits)
        case 921: Fixed<921>.mark(storage, to: bits)
        case 923: Fixed<923>.mark(storage, to: bits)
        case 925: Fixed<925>.mark(storage, to: bits)
        case 927: Fixed<927>.mark(storage, to: bits)
        case 929: Fixed<929>.mark(storage, to: bits)
        case 931: Fixed<931>.mark(storage, to: bits)
        case 933: Fixed<933>.mark(storage, to: bits)
        case 935: Fixed<935>.mark(storage, to: bits)
        case 937: Fixed<937>.mark(storage, to: bits)
        case 939: Fixed<939>.mark(storage, to: bits)
        case 941: Fixed<941>.mark(storage, to: bits)
        case 943: Fixed<943>.mark(storage, to: bits)
        case 945: Fixed<945>.mark(storage, to: bits)
        case 947: Fixed<947>.mark(storage, to: bits)
        case 949: Fixed<949>.mark(storage, to: bits)
        case 951: Fixed<951>.mark(storage, to: bits)
        case 953: Fixed<953>.mark(storage, to: bits)
        case 955: Fixed<955>.mark(storage, to: bits)
        case 957: Fixed<957>.mark(storage, to: bits)
        case 959: Fixed<959>.mark(storage, to: bits)
        case 961: Fixed<961>.mark(storage, to: bits)
        case 963: Fixed<963>.mark(storage, to: bits)
        case 965: Fixed<965>.mark(storage, to: bits)
        case 967: Fixed<967>.mark(storage, to: bits)
        case 969: Fixed<969>.mark(storage, to: bits)
        case 971: Fixed<971>.mark(storage, to: bits)
        case 973: Fixed<973>.mark(storage, to: bits)
        case 975: Fixed<975>.mark(storage, to: bits)
        case 977: Fixed<977>.mark(storage, to: bits)
        case 979: Fixed<979>.mark(storage, to: bits)
        case 981: Fixed<981>.mark(storage, to: bits)
        case 983: Fixed<983>.mark(storage, to: bits)
        case 985: Fixed<985>.mark(storage, to: bits)
        case 987: Fixed<987>.mark(storage, to: bits)
        case 989: Fixed<989>.mark(storage, to: bits)
        case 991: Fixed<991>.mark(storage, to: bits)
        case 993: Fixed<993>.mark(storage, to: bits)
        case 995: Fixed<995>.mark(storage, to: bits)
        case 997: Fixed<997>.mark(storage, to: bits)
        #endif
        default: markSparseMultiples(of: p, from: square)
        }
    }

    // The marking code for one odd factor. Swift compiles a separate copy for each `p`,
    // in which everything that follows from `p` alone is a constant. Each type uses the
    // form that measured fastest for its factors. `most` is the most chunks in a group,
    // which keeps the code to copy small.

    /// Factors 3 to 31, in chunks of 256 bits.
    private enum Small<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            sweepLanes(storage, of: p, to: end, most: 32)
        }
    }

    /// Factors 33 to 63. Plain words suit arm64 better. On x86-64 the compiler would turn
    /// a loop over them into gathers and scatters, which some processors run slowly.
    private enum Middle<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            #if arch(arm64)
            sweepWords(storage, of: p, to: end, most: 64)
            #else
            sweepLanes(storage, of: p, to: end, most: 64)
            #endif
        }
    }

    #if arch(arm64)
    /// Factors above 64, whose multiples each have a 64-bit word of their own. A group is
    /// 64 multiples in p words, and starts at p².
    private enum Spaced<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            let square = (p * p - 3) / 2
            let words = end / 64 * 64
            let marks = square < words ? (words - 1 - square) / p + 1 : 0
            var group = UnsafeMutableRawPointer(storage) + square / 64 * 8
            for _ in 0..<marks / 64 {
                writeOut(64, most: 64) { markWord(group, square % 64 + $0 * p) }
                group += 8 * p
            }
            let rest = marks % 64
            writeOut(64, most: 64) { if $0 < rest { markWord(group, square % 64 + $0 * p) } }
            markSingles(storage, of: p, from: square + marks * p, to: end)
        }

        /// Marks one multiple, the only one in its 64-bit word.
        @inline(always)
        static func markWord(_ group: UnsafeMutableRawPointer, _ bit: Int) {
            let value = UInt64(littleEndian: group.loadUnaligned(fromByteOffset: bit / 64 * 8, as: UInt64.self))
            let marked = value | 1 << (bit % 64)
            group.storeBytes(of: marked.littleEndian, toByteOffset: bit / 64 * 8, as: UInt64.self)
        }
    }
    #else
    /// Factors from 65, in chunks with at most one multiple in each 64-bit lane.
    private enum Large<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            sweepWhole(storage, of: p, to: end, most: 128)
        }
    }

    private enum Wide<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            sweepWhole(storage, of: p, to: end, most: 256)
        }
    }

    /// Factors above those, in groups of eight multiples in p bytes, which start at p².
    /// Each multiple has a byte of its own.
    private enum Fixed<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            let square = (p * p - 3) / 2
            let marks = square < end ? (end - 1 - square) / p + 1 : 0
            var group = storage + square / 8
            for _ in 0..<marks / 8 {
                markByte(group, square % 8); markByte(group, square % 8 + p)
                markByte(group, square % 8 + 2 * p); markByte(group, square % 8 + 3 * p)
                markByte(group, square % 8 + 4 * p); markByte(group, square % 8 + 5 * p)
                markByte(group, square % 8 + 6 * p); markByte(group, square % 8 + 7 * p)
                group += p
            }
            let rest = marks % 8
            if rest > 0 { markByte(group, square % 8) }
            if rest > 1 { markByte(group, square % 8 + p) }
            if rest > 2 { markByte(group, square % 8 + 2 * p) }
            if rest > 3 { markByte(group, square % 8 + 3 * p) }
            if rest > 4 { markByte(group, square % 8 + 4 * p) }
            if rest > 5 { markByte(group, square % 8 + 5 * p) }
            if rest > 6 { markByte(group, square % 8 + 6 * p) }
        }

        /// Marks one multiple, the only one in its byte.
        @inline(always)
        static func markByte(_ group: UnsafeMutablePointer<UInt8>, _ bit: Int) {
            group[bit / 8] |= 1 << (bit % 8)
        }
    }
    #endif

    /// Eight consecutive multiples fall on all eight bit offsets
    /// within a byte, and their byte offsets repeat every p bytes, so one loop marks
    /// a group of eight per iteration, each with its own single-bit mask. The first
    /// multiple, p², falls at bit offset 7 when p ≡ 1 or 7 (mod 8) and at 3 when
    /// p ≡ 3 or 5, which fixes the masks; these four cases cover every odd factor.
    private func markSparseMultiples(of p: Int, from square: Int) {
        switch p & 7 {
        case 1:
            markSparseGroups(of: p, from: square, 0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40)
        case 3:
            markSparseGroups(of: p, from: square, 0x08, 0x40, 0x02, 0x10, 0x80, 0x04, 0x20, 0x01)
        case 5:
            markSparseGroups(of: p, from: square, 0x08, 0x01, 0x20, 0x04, 0x80, 0x10, 0x02, 0x40)
        default: // p & 7 == 7
            markSparseGroups(of: p, from: square, 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01)
        }
    }

    /// Mark groups of eight in ascending order, then up to seven remaining
    /// multiples. Enumeration ignores any padding bits in the last byte.
    @inline(always)
    private func markSparseGroups(
        of p: Int, from first: Int,
        _ m0: UInt8, _ m1: UInt8, _ m2: UInt8, _ m3: UInt8,
        _ m4: UInt8, _ m5: UInt8, _ m6: UInt8, _ m7: UInt8
    ) {
        let bytes = storage
        let bit = first & 7
        let r1 = (bit + p) >> 3
        let r2 = (bit + 2 * p) >> 3
        let r3 = (bit + 3 * p) >> 3
        let r4 = (bit + 4 * p) >> 3
        let r5 = (bit + 5 * p) >> 3
        let r6 = (bit + 6 * p) >> 3
        let r7 = (bit + 7 * p) >> 3

        // A group fits while its last multiple, r7 bytes on, is inside the sieve.
        let room = byteCount - r7 - (first >> 3)
        let groups = room > 0 ? (room + p - 1) / p : 0
        let tail = first + groups * 8 * p

        // Wrapping additions change no result here; they only drop overflow checks.
        var byte = first >> 3
        let stop = byte + groups * p
        while byte != stop {
            bytes[byte] |= m0
            bytes[byte &+ r1] |= m1
            bytes[byte &+ r2] |= m2
            bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4
            bytes[byte &+ r5] |= m5
            bytes[byte &+ r6] |= m6
            bytes[byte &+ r7] |= m7
            byte &+= p
        }
        markSingles(storage, of: p, from: tail, to: byteCount << 3)
    }

    func primes() -> [Int] {
        guard limit >= 2 else { return [] }
        var result = [2]
        for byte in 0..<byteCount {
            var candidates = ~storage[byte]
            if byte == byteCount - 1, oddCount & 7 != 0 {
                candidates &= (UInt8(1) << (oddCount & 7)) - 1
            }
            while candidates != 0 {
                let index = byte * 8 + candidates.trailingZeroBitCount
                result.append(index * 2 + 3)
                candidates &= candidates - 1
            }
        }
        return result
    }

    func withStorage<R>(_ body: (UnsafeRawPointer?) -> R) -> R {
        body(byteCount == 0 ? nil : UnsafeRawPointer(storage))
    }
}

/// Marks single multiples of p from bit `start` up to bit `end`.
@inline(always)
private func markSingles(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, from start: Int, to end: Int) {
    var bit = start
    while bit < end {
        storage[bit >> 3] |= UInt8(1) << (bit & 7)
        bit &+= p
    }
}

/// Marks every multiple of p from p² up to bit `end`, in ascending order, in chunks of
/// 256 bits, each loaded and stored once.
@inline(always)
private func sweepLanes(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, to end: Int, most: Int) {
    let bytes = UnsafeMutableRawPointer(storage)
    let square = (p * p - 3) / 2
    let first = square / 256 + 1
    guard first * 256 <= end else {
        markSingles(storage, of: p, from: square, to: end)
        return
    }
    // The chunk that holds p², from p² on. After it the positions repeat every p chunks.
    markLanes(bytes, first - 1, from: square, of: p)
    let start = p - 1 - (first * 256 - square - 1) % p
    let groups = (end / 256 - first) / p
    var group = bytes + first * (256 / 8)
    for _ in 0..<groups {
        writeOut(p, most: most) { markLanes(group, $0, from: start, of: p) }
        group += 256 / 8 * p
    }
    // Fewer than p whole chunks remain, plus any partial one.
    let chunks = (end / 256 - first) % p
    writeOut(p, most: most) { if $0 < chunks { markLanes(group, $0, from: start, of: p) } }
    let marks = chunks * 256 > start ? (chunks * 256 - start + p - 1) / p : 0
    markSingles(storage, of: p, from: (first + groups * p) * 256 + start + marks * p, to: end)
}

/// Marks one chunk for a factor below 64, in four 64-bit lanes.
@inline(always)
private func markLanes(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int) {
    var chunk = base.loadUnaligned(fromByteOffset: index &* 32, as: SIMD4<UInt64>.self)
    chunk[0] = marked(chunk[0], word: index &* 4, from: start, of: p)
    chunk[1] = marked(chunk[1], word: index &* 4 &+ 1, from: start, of: p)
    chunk[2] = marked(chunk[2], word: index &* 4 &+ 2, from: start, of: p)
    chunk[3] = marked(chunk[3], word: index &* 4 &+ 3, from: start, of: p)
    base.storeBytes(of: chunk, toByteOffset: index &* 32, as: SIMD4<UInt64>.self)
}

#if arch(arm64)
/// Marks every multiple of p from p² up to bit `end`, in ascending order, in chunks of
/// 64 bits, each loaded and stored once.
@inline(always)
private func sweepWords(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, to end: Int, most: Int) {
    let bytes = UnsafeMutableRawPointer(storage)
    let square = (p * p - 3) / 2
    let first = square / 64 + 1
    guard first * 64 <= end else {
        markSingles(storage, of: p, from: square, to: end)
        return
    }
    // The chunk that holds p², from p² on. After it the positions repeat every p chunks.
    markWord(bytes, first - 1, from: square, of: p)
    let start = p - 1 - (first * 64 - square - 1) % p
    let groups = (end / 64 - first) / p
    var group = bytes + first * (64 / 8)
    for _ in 0..<groups {
        writeOut(p, most: most) { markWord(group, $0, from: start, of: p) }
        group += 64 / 8 * p
    }
    // Fewer than p whole chunks remain, plus any partial one.
    let chunks = (end / 64 - first) % p
    writeOut(p, most: most) { if $0 < chunks { markWord(group, $0, from: start, of: p) } }
    let marks = chunks * 64 > start ? (chunks * 64 - start + p - 1) / p : 0
    markSingles(storage, of: p, from: (first + groups * p) * 64 + start + marks * p, to: end)
}

/// Marks one 64-bit word.
@inline(always)
private func markWord(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int) {
    let word = base.loadUnaligned(fromByteOffset: index &* 8, as: UInt64.self)
    base.storeBytes(of: marked(word, word: index, from: start, of: p), toByteOffset: index &* 8, as: UInt64.self)
}
#else
/// Marks every multiple of p from p² up to bit `end`, in ascending order, in chunks of
/// 512 bits, each loaded and stored once.
@inline(always)
private func sweepWhole(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, to end: Int, most: Int) {
    let bytes = UnsafeMutableRawPointer(storage)
    let square = (p * p - 3) / 2
    let first = square / 512 + 1
    guard first * 512 <= end else {
        markSingles(storage, of: p, from: square, to: end)
        return
    }
    // The chunk that holds p², from p² on. After it the positions repeat every p chunks.
    markWhole(bytes, first - 1, from: square, of: p)
    let start = p - 1 - (first * 512 - square - 1) % p
    let groups = (end / 512 - first) / p
    var group = bytes + first * (512 / 8)
    for _ in 0..<groups {
        writeOut(p, most: most) { markWhole(group, $0, from: start, of: p) }
        group += 512 / 8 * p
    }
    // Fewer than p whole chunks remain, plus any partial one.
    let chunks = (end / 512 - first) % p
    writeOut(p, most: most) { if $0 < chunks { markWhole(group, $0, from: start, of: p) } }
    let marks = chunks * 512 > start ? (chunks * 512 - start + p - 1) / p : 0
    markSingles(storage, of: p, from: (first + groups * p) * 512 + start + marks * p, to: end)
}

/// Marks one chunk for a factor above 64, each multiple with an OR of the whole chunk.
@inline(always)
private func markWhole(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int) {
    var chunk = base.loadUnaligned(fromByteOffset: index &* 64, as: SIMD8<UInt64>.self)
    let bit = firstBit(from: index &* 512, start: start, of: p)
    mark(&chunk, bit)
    mark(&chunk, bit &+ 1 &* p)
    mark(&chunk, bit &+ 2 &* p)
    mark(&chunk, bit &+ 3 &* p)
    mark(&chunk, bit &+ 4 &* p)
    mark(&chunk, bit &+ 5 &* p)
    mark(&chunk, bit &+ 6 &* p)
    mark(&chunk, bit &+ 7 &* p)
    base.storeBytes(of: chunk, toByteOffset: index &* 64, as: SIMD8<UInt64>.self)
}

/// Marks one bit of a chunk with one OR. The compiler then keeps the chunk in one piece
/// even when some lanes have no multiple.
@inline(always)
private func mark(_ chunk: inout SIMD8<UInt64>, _ bit: Int) {
    guard bit < 512 else { return }
    var mark = SIMD8<UInt64>(repeating: 0)
    mark[bit >> 6] = (UInt64(1) &<< (bit & 63)).littleEndian
    chunk = unsafeBitCast(Builtin.or_Vec8xInt64(chunk._storage._value, mark._storage._value), to: SIMD8<UInt64>.self)
}
#endif

/// Marks each multiple of p in one 64-bit word individually, counting from bit `start`.
/// Words are little-endian, so bit i is bit i & 7 of byte i >> 3.
@inline(always)
private func marked(_ value: UInt64, word: Int, from start: Int, of p: Int) -> UInt64 {
    var value = UInt64(littleEndian: value)
    var bit = firstBit(from: word &* 64, start: start, of: p)
    while bit < 64 {
        value |= 1 &<< bit
        bit &+= p
    }
    return value.littleEndian
}

/// The first multiple of p at or after bit `position`, as an offset from it. The
/// multiples are counted from bit `start`.
@inline(always)
private func firstBit(from position: Int, start: Int, of p: Int) -> Int {
    let gap = position &- start
    return gap > 0 ? p &- 1 &- Int(UInt(bitPattern: gap &- 1) % UInt(bitPattern: p)) : 0 &- gap
}

/// Calls `body` with 0, 1, 2, … below `count`, as separate calls instead of a loop. The
/// compiler then knows the number in each call. It leaves a long loop as it is, and would
/// work out every position at run time. `most` is 32, 64, 128 or 256, and at least `count`.
///
/// `@inline(always)` matters here and above: without it some of these functions stay
/// separate, and the sieve takes several times as long.
@inline(always)
private func writeOut(_ count: Int, most: Int, _ body: (Int) -> Void) {
    @inline(always)
    func one(_ i: Int) { if i < count { body(i) } }
    @inline(always)
    func eight(_ i: Int) {
        one(i); one(i &+ 1); one(i &+ 2); one(i &+ 3)
        one(i &+ 4); one(i &+ 5); one(i &+ 6); one(i &+ 7)
    }
    eight(0); eight(8); eight(16); eight(24)
    if most > 32 { eight(32); eight(40); eight(48); eight(56) }
    if most > 64 { eight(64); eight(72); eight(80); eight(88); eight(96); eight(104) }
    if most > 112 { eight(112); eight(120) }
    if most > 128 {
        eight(128); eight(136); eight(144); eight(152); eight(160); eight(168); eight(176); eight(184)
        eight(192); eight(200); eight(208); eight(216); eight(224); eight(232); eight(240); eight(248)
    }
}

/// Marks every multiple of p from p² up to bit `end`, in ascending order, in chunks of
/// 256 bits, each loaded and stored once.
@inline(always)
private func sweepWhole4(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, to end: Int, most: Int) {
    let bytes = UnsafeMutableRawPointer(storage)
    let square = (p * p - 3) / 2
    let first = square / 256 + 1
    guard first * 256 <= end else {
        markSingles(storage, of: p, from: square, to: end)
        return
    }
    // The chunk that holds p², from p² on. After it the positions repeat every p chunks.
    markWhole4(bytes, first - 1, from: square, of: p)
    let start = p - 1 - (first * 256 - square - 1) % p
    let groups = (end / 256 - first) / p
    var group = bytes + first * (256 / 8)
    for _ in 0..<groups {
        writeOut(p, most: most) { markWhole4(group, $0, from: start, of: p) }
        group += 256 / 8 * p
    }
    // Fewer than p whole chunks remain, plus any partial one.
    let chunks = (end / 256 - first) % p
    writeOut(p, most: most) { if $0 < chunks { markWhole4(group, $0, from: start, of: p) } }
    let marks = chunks * 256 > start ? (chunks * 256 - start + p - 1) / p : 0
    markSingles(storage, of: p, from: (first + groups * p) * 256 + start + marks * p, to: end)
}

/// Marks one chunk for a factor above 64, each multiple with an OR of the whole chunk.
@inline(always)
private func markWhole4(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int) {
    var chunk = base.loadUnaligned(fromByteOffset: index &* 32, as: SIMD4<UInt64>.self)
    let bit = firstBit(from: index &* 256, start: start, of: p)
    mark(&chunk, bit)
    mark(&chunk, bit &+ 1 &* p)
    mark(&chunk, bit &+ 2 &* p)
    mark(&chunk, bit &+ 3 &* p)
    base.storeBytes(of: chunk, toByteOffset: index &* 32, as: SIMD4<UInt64>.self)
}

/// Marks one bit of a chunk with one OR. The compiler then keeps the chunk in one piece
/// even when some lanes have no multiple.
@inline(always)
private func mark(_ chunk: inout SIMD4<UInt64>, _ bit: Int) {
    guard bit < 256 else { return }
    var mark = SIMD4<UInt64>(repeating: 0)
    mark[bit >> 6] = (UInt64(1) &<< (bit & 63)).littleEndian
    chunk = unsafeBitCast(Builtin.or_Vec4xInt64(chunk._storage._value, mark._storage._value), to: SIMD4<UInt64>.self)
}

private enum Tx112<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) { sweepWhole(storage, of: p, to: end, most: 112) }
}
private enum T4x112<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) { sweepWhole4(storage, of: p, to: end, most: 112) }
}
private enum Tx128<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) { sweepWhole(storage, of: p, to: end, most: 128) }
}
private enum T4x128<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) { sweepWhole4(storage, of: p, to: end, most: 128) }
}
private enum Tx256<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) { sweepWhole(storage, of: p, to: end, most: 256) }
}
private enum T4x256<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) { sweepWhole4(storage, of: p, to: end, most: 256) }
}
private enum TF<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
        let square = (p * p - 3) / 2
        let marks = square < end ? (end - 1 - square) / p + 1 : 0
        var group = storage + square / 8
        for _ in 0..<marks / 8 {
            markByte(group, square % 8); markByte(group, square % 8 + p)
            markByte(group, square % 8 + 2 * p); markByte(group, square % 8 + 3 * p)
            markByte(group, square % 8 + 4 * p); markByte(group, square % 8 + 5 * p)
            markByte(group, square % 8 + 6 * p); markByte(group, square % 8 + 7 * p)
            group += p
        }
        let rest = marks % 8
        if rest > 0 { markByte(group, square % 8) }
        if rest > 1 { markByte(group, square % 8 + p) }
        if rest > 2 { markByte(group, square % 8 + 2 * p) }
        if rest > 3 { markByte(group, square % 8 + 3 * p) }
        if rest > 4 { markByte(group, square % 8 + 4 * p) }
        if rest > 5 { markByte(group, square % 8 + 5 * p) }
        if rest > 6 { markByte(group, square % 8 + 6 * p) }
    }

    /// Marks one multiple, the only one in its byte.
    @inline(always)
    static func markByte(_ group: UnsafeMutablePointer<UInt8>, _ bit: Int) {
        group[bit / 8] |= 1 << (bit % 8)
    }
}

extension PrimeSieve {
    static func table(passes: Int) {
        typealias Mark = (UnsafeMutablePointer<UInt8>, Int) -> Void
        let primes = [3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97, 101, 103, 107, 109, 113, 127, 131, 137, 139, 149, 151, 157, 163, 167, 173, 179, 181, 191, 193, 197, 199, 211, 223, 227, 229, 233, 239, 241, 251, 257, 263, 269, 271, 277, 281, 283, 293, 307, 311, 313, 317, 331, 337, 347, 349, 353, 359, 367, 373, 379, 383, 389, 397, 401, 409, 419, 421, 431, 433, 439, 443, 449, 457, 461, 463, 467, 479, 487, 491, 499, 503, 509, 521, 523, 541, 547, 557, 563, 569, 571, 577, 587, 593, 599, 601, 607, 613, 617, 619, 631, 641, 643, 647, 653, 659, 661, 673, 677, 683, 691, 701, 709, 719, 727, 733, 739, 743, 751, 757, 761, 769, 773, 787, 797, 809, 811, 821, 823, 827, 829, 839, 853, 857, 859, 863, 877, 881, 883, 887, 907, 911, 919, 929, 937, 941, 947, 953, 967, 971, 977, 983, 991, 997]
        let w512: [Int: Mark] = [
            67: { Tx112<67>.mark($0, to: $1) },
            71: { Tx112<71>.mark($0, to: $1) },
            73: { Tx112<73>.mark($0, to: $1) },
            79: { Tx112<79>.mark($0, to: $1) },
            83: { Tx112<83>.mark($0, to: $1) },
            89: { Tx112<89>.mark($0, to: $1) },
            97: { Tx112<97>.mark($0, to: $1) },
            101: { Tx112<101>.mark($0, to: $1) },
            103: { Tx112<103>.mark($0, to: $1) },
            107: { Tx112<107>.mark($0, to: $1) },
            109: { Tx112<109>.mark($0, to: $1) },
            113: { Tx128<113>.mark($0, to: $1) },
            127: { Tx128<127>.mark($0, to: $1) },
            131: { Tx256<131>.mark($0, to: $1) },
            137: { Tx256<137>.mark($0, to: $1) },
            139: { Tx256<139>.mark($0, to: $1) },
            149: { Tx256<149>.mark($0, to: $1) },
            151: { Tx256<151>.mark($0, to: $1) },
            157: { Tx256<157>.mark($0, to: $1) },
            163: { Tx256<163>.mark($0, to: $1) },
            167: { Tx256<167>.mark($0, to: $1) },
            173: { Tx256<173>.mark($0, to: $1) },
            179: { Tx256<179>.mark($0, to: $1) },
            181: { Tx256<181>.mark($0, to: $1) },
            191: { Tx256<191>.mark($0, to: $1) },
            193: { Tx256<193>.mark($0, to: $1) },
            197: { Tx256<197>.mark($0, to: $1) },
            199: { Tx256<199>.mark($0, to: $1) },
            211: { Tx256<211>.mark($0, to: $1) },
            223: { Tx256<223>.mark($0, to: $1) },
            227: { Tx256<227>.mark($0, to: $1) },
            229: { Tx256<229>.mark($0, to: $1) },
            233: { Tx256<233>.mark($0, to: $1) },
            239: { Tx256<239>.mark($0, to: $1) },
            241: { Tx256<241>.mark($0, to: $1) },
            251: { Tx256<251>.mark($0, to: $1) }
        ]
        let w256: [Int: Mark] = [
            67: { T4x112<67>.mark($0, to: $1) },
            71: { T4x112<71>.mark($0, to: $1) },
            73: { T4x112<73>.mark($0, to: $1) },
            79: { T4x112<79>.mark($0, to: $1) },
            83: { T4x112<83>.mark($0, to: $1) },
            89: { T4x112<89>.mark($0, to: $1) },
            97: { T4x112<97>.mark($0, to: $1) },
            101: { T4x112<101>.mark($0, to: $1) },
            103: { T4x112<103>.mark($0, to: $1) },
            107: { T4x112<107>.mark($0, to: $1) },
            109: { T4x112<109>.mark($0, to: $1) },
            113: { T4x128<113>.mark($0, to: $1) },
            127: { T4x128<127>.mark($0, to: $1) },
            131: { T4x256<131>.mark($0, to: $1) },
            137: { T4x256<137>.mark($0, to: $1) },
            139: { T4x256<139>.mark($0, to: $1) },
            149: { T4x256<149>.mark($0, to: $1) },
            151: { T4x256<151>.mark($0, to: $1) },
            157: { T4x256<157>.mark($0, to: $1) },
            163: { T4x256<163>.mark($0, to: $1) },
            167: { T4x256<167>.mark($0, to: $1) },
            173: { T4x256<173>.mark($0, to: $1) },
            179: { T4x256<179>.mark($0, to: $1) },
            181: { T4x256<181>.mark($0, to: $1) },
            191: { T4x256<191>.mark($0, to: $1) },
            193: { T4x256<193>.mark($0, to: $1) },
            197: { T4x256<197>.mark($0, to: $1) },
            199: { T4x256<199>.mark($0, to: $1) },
            211: { T4x256<211>.mark($0, to: $1) },
            223: { T4x256<223>.mark($0, to: $1) },
            227: { T4x256<227>.mark($0, to: $1) },
            229: { T4x256<229>.mark($0, to: $1) },
            233: { T4x256<233>.mark($0, to: $1) },
            239: { T4x256<239>.mark($0, to: $1) },
            241: { T4x256<241>.mark($0, to: $1) },
            251: { T4x256<251>.mark($0, to: $1) }
        ]
        let fixed: [Int: Mark] = [
            67: { TF<67>.mark($0, to: $1) },
            71: { TF<71>.mark($0, to: $1) },
            73: { TF<73>.mark($0, to: $1) },
            79: { TF<79>.mark($0, to: $1) },
            83: { TF<83>.mark($0, to: $1) },
            89: { TF<89>.mark($0, to: $1) },
            97: { TF<97>.mark($0, to: $1) },
            101: { TF<101>.mark($0, to: $1) },
            103: { TF<103>.mark($0, to: $1) },
            107: { TF<107>.mark($0, to: $1) },
            109: { TF<109>.mark($0, to: $1) },
            113: { TF<113>.mark($0, to: $1) },
            127: { TF<127>.mark($0, to: $1) },
            131: { TF<131>.mark($0, to: $1) },
            137: { TF<137>.mark($0, to: $1) },
            139: { TF<139>.mark($0, to: $1) },
            149: { TF<149>.mark($0, to: $1) },
            151: { TF<151>.mark($0, to: $1) },
            157: { TF<157>.mark($0, to: $1) },
            163: { TF<163>.mark($0, to: $1) },
            167: { TF<167>.mark($0, to: $1) },
            173: { TF<173>.mark($0, to: $1) },
            179: { TF<179>.mark($0, to: $1) },
            181: { TF<181>.mark($0, to: $1) },
            191: { TF<191>.mark($0, to: $1) },
            193: { TF<193>.mark($0, to: $1) },
            197: { TF<197>.mark($0, to: $1) },
            199: { TF<199>.mark($0, to: $1) },
            211: { TF<211>.mark($0, to: $1) },
            223: { TF<223>.mark($0, to: $1) },
            227: { TF<227>.mark($0, to: $1) },
            229: { TF<229>.mark($0, to: $1) },
            233: { TF<233>.mark($0, to: $1) },
            239: { TF<239>.mark($0, to: $1) },
            241: { TF<241>.mark($0, to: $1) },
            251: { TF<251>.mark($0, to: $1) },
            257: { TF<257>.mark($0, to: $1) },
            263: { TF<263>.mark($0, to: $1) },
            269: { TF<269>.mark($0, to: $1) },
            271: { TF<271>.mark($0, to: $1) },
            277: { TF<277>.mark($0, to: $1) },
            281: { TF<281>.mark($0, to: $1) },
            283: { TF<283>.mark($0, to: $1) },
            293: { TF<293>.mark($0, to: $1) },
            307: { TF<307>.mark($0, to: $1) },
            311: { TF<311>.mark($0, to: $1) },
            313: { TF<313>.mark($0, to: $1) },
            317: { TF<317>.mark($0, to: $1) },
            331: { TF<331>.mark($0, to: $1) },
            337: { TF<337>.mark($0, to: $1) },
            347: { TF<347>.mark($0, to: $1) },
            349: { TF<349>.mark($0, to: $1) },
            353: { TF<353>.mark($0, to: $1) },
            359: { TF<359>.mark($0, to: $1) },
            367: { TF<367>.mark($0, to: $1) },
            373: { TF<373>.mark($0, to: $1) },
            379: { TF<379>.mark($0, to: $1) },
            383: { TF<383>.mark($0, to: $1) },
            389: { TF<389>.mark($0, to: $1) },
            397: { TF<397>.mark($0, to: $1) },
            401: { TF<401>.mark($0, to: $1) },
            409: { TF<409>.mark($0, to: $1) },
            419: { TF<419>.mark($0, to: $1) },
            421: { TF<421>.mark($0, to: $1) },
            431: { TF<431>.mark($0, to: $1) },
            433: { TF<433>.mark($0, to: $1) },
            439: { TF<439>.mark($0, to: $1) },
            443: { TF<443>.mark($0, to: $1) },
            449: { TF<449>.mark($0, to: $1) },
            457: { TF<457>.mark($0, to: $1) },
            461: { TF<461>.mark($0, to: $1) },
            463: { TF<463>.mark($0, to: $1) },
            467: { TF<467>.mark($0, to: $1) },
            479: { TF<479>.mark($0, to: $1) },
            487: { TF<487>.mark($0, to: $1) },
            491: { TF<491>.mark($0, to: $1) },
            499: { TF<499>.mark($0, to: $1) },
            503: { TF<503>.mark($0, to: $1) },
            509: { TF<509>.mark($0, to: $1) },
            521: { TF<521>.mark($0, to: $1) },
            523: { TF<523>.mark($0, to: $1) },
            541: { TF<541>.mark($0, to: $1) },
            547: { TF<547>.mark($0, to: $1) },
            557: { TF<557>.mark($0, to: $1) },
            563: { TF<563>.mark($0, to: $1) },
            569: { TF<569>.mark($0, to: $1) },
            571: { TF<571>.mark($0, to: $1) },
            577: { TF<577>.mark($0, to: $1) },
            587: { TF<587>.mark($0, to: $1) },
            593: { TF<593>.mark($0, to: $1) },
            599: { TF<599>.mark($0, to: $1) },
            601: { TF<601>.mark($0, to: $1) },
            607: { TF<607>.mark($0, to: $1) },
            613: { TF<613>.mark($0, to: $1) },
            617: { TF<617>.mark($0, to: $1) },
            619: { TF<619>.mark($0, to: $1) },
            631: { TF<631>.mark($0, to: $1) },
            641: { TF<641>.mark($0, to: $1) },
            643: { TF<643>.mark($0, to: $1) },
            647: { TF<647>.mark($0, to: $1) },
            653: { TF<653>.mark($0, to: $1) },
            659: { TF<659>.mark($0, to: $1) },
            661: { TF<661>.mark($0, to: $1) },
            673: { TF<673>.mark($0, to: $1) },
            677: { TF<677>.mark($0, to: $1) },
            683: { TF<683>.mark($0, to: $1) },
            691: { TF<691>.mark($0, to: $1) },
            701: { TF<701>.mark($0, to: $1) },
            709: { TF<709>.mark($0, to: $1) },
            719: { TF<719>.mark($0, to: $1) },
            727: { TF<727>.mark($0, to: $1) },
            733: { TF<733>.mark($0, to: $1) },
            739: { TF<739>.mark($0, to: $1) },
            743: { TF<743>.mark($0, to: $1) },
            751: { TF<751>.mark($0, to: $1) },
            757: { TF<757>.mark($0, to: $1) },
            761: { TF<761>.mark($0, to: $1) },
            769: { TF<769>.mark($0, to: $1) },
            773: { TF<773>.mark($0, to: $1) },
            787: { TF<787>.mark($0, to: $1) },
            797: { TF<797>.mark($0, to: $1) },
            809: { TF<809>.mark($0, to: $1) },
            811: { TF<811>.mark($0, to: $1) },
            821: { TF<821>.mark($0, to: $1) },
            823: { TF<823>.mark($0, to: $1) },
            827: { TF<827>.mark($0, to: $1) },
            829: { TF<829>.mark($0, to: $1) },
            839: { TF<839>.mark($0, to: $1) },
            853: { TF<853>.mark($0, to: $1) },
            857: { TF<857>.mark($0, to: $1) },
            859: { TF<859>.mark($0, to: $1) },
            863: { TF<863>.mark($0, to: $1) },
            877: { TF<877>.mark($0, to: $1) },
            881: { TF<881>.mark($0, to: $1) },
            883: { TF<883>.mark($0, to: $1) },
            887: { TF<887>.mark($0, to: $1) },
            907: { TF<907>.mark($0, to: $1) },
            911: { TF<911>.mark($0, to: $1) },
            919: { TF<919>.mark($0, to: $1) },
            929: { TF<929>.mark($0, to: $1) },
            937: { TF<937>.mark($0, to: $1) },
            941: { TF<941>.mark($0, to: $1) },
            947: { TF<947>.mark($0, to: $1) },
            953: { TF<953>.mark($0, to: $1) },
            967: { TF<967>.mark($0, to: $1) },
            971: { TF<971>.mark($0, to: $1) },
            977: { TF<977>.mark($0, to: $1) },
            983: { TF<983>.mark($0, to: $1) },
            991: { TF<991>.mark($0, to: $1) },
            997: { TF<997>.mark($0, to: $1) }
        ]
        let sieve = PrimeSieve(limit: 1_000_000)
        func now() -> Int {
            var t = timespec()
            clock_gettime(CLOCK_MONOTONIC, &t)
            return t.tv_sec * 1_000_000_000 + t.tv_nsec
        }
        let bits = sieve.byteCount << 3
        for (name, marks) in [("sparse", [:]), ("w256", w256), ("w512", w512), ("fixed", fixed)] {
            var times = [[Int]](repeating: [], count: primes.count)
            var empty = [Int]()
            let list = primes.map { marks[$0] }
            for _ in 0..<passes {
                memset(sieve.storage, 0, sieve.byteCount)
                for (i, p) in primes.enumerated() {
                    let start = now()
                    if let mark = list[i] { mark(sieve.storage, bits) } else if p < 64 { sieve.markMultiples(of: p, from: (p * p - 3) / 2) } else { sieve.markSparseMultiples(of: p, from: (p * p - 3) / 2) }
                    times[i].append(now() - start)
                }
                let start = now()
                empty.append(now() - start)
            }
            precondition(sieve.primes().count == 78_498)
            let clock = empty.sorted()[passes / 2]
            let medians = times.map { $0.sorted()[passes / 2] - clock }
            print("table", name, clock, medians.reduce(0, +), medians.map(String.init).joined(separator: " "))
        }
        print("primes", primes.map(String.init).joined(separator: " "))
    }
}
