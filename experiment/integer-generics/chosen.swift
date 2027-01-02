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
        case 31: Middle<31>.mark(storage, to: oddCount)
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
        case 181: Wider<181>.mark(storage, to: bits)
        case 183: Wider<183>.mark(storage, to: bits)
        case 185: Wider<185>.mark(storage, to: bits)
        case 187: Wider<187>.mark(storage, to: bits)
        case 189: Wider<189>.mark(storage, to: bits)
        case 191: Wider<191>.mark(storage, to: bits)
        case 193: Wider<193>.mark(storage, to: bits)
        case 195: Wider<195>.mark(storage, to: bits)
        case 197: Wider<197>.mark(storage, to: bits)
        case 199: Wider<199>.mark(storage, to: bits)
        case 201: Wider<201>.mark(storage, to: bits)
        case 203: Wider<203>.mark(storage, to: bits)
        case 205: Wider<205>.mark(storage, to: bits)
        case 207: Wider<207>.mark(storage, to: bits)
        case 209: Wider<209>.mark(storage, to: bits)
        case 211: Wider<211>.mark(storage, to: bits)
        case 213: Wider<213>.mark(storage, to: bits)
        case 215: Wider<215>.mark(storage, to: bits)
        case 217: Wider<217>.mark(storage, to: bits)
        case 219: Wider<219>.mark(storage, to: bits)
        case 221: Wider<221>.mark(storage, to: bits)
        case 223: Wider<223>.mark(storage, to: bits)
        case 225: Wider<225>.mark(storage, to: bits)
        case 227: Wider<227>.mark(storage, to: bits)
        case 229: Wider<229>.mark(storage, to: bits)
        case 231: Wider<231>.mark(storage, to: bits)
        case 233: Wider<233>.mark(storage, to: bits)
        case 235: Wider<235>.mark(storage, to: bits)
        case 237: Wider<237>.mark(storage, to: bits)
        case 239: Wider<239>.mark(storage, to: bits)
        case 241: Wider<241>.mark(storage, to: bits)
        case 243: Wider<243>.mark(storage, to: bits)
        case 245: Wider<245>.mark(storage, to: bits)
        case 247: Wider<247>.mark(storage, to: bits)
        case 249: Wider<249>.mark(storage, to: bits)
        case 251: Wider<251>.mark(storage, to: bits)
        case 253: Wider<253>.mark(storage, to: bits)
        case 255: Wider<255>.mark(storage, to: bits)
        case 257: Far<257>.mark(storage, to: bits)
        case 259: Far<259>.mark(storage, to: bits)
        case 261: Far<261>.mark(storage, to: bits)
        case 263: Far<263>.mark(storage, to: bits)
        case 265: Far<265>.mark(storage, to: bits)
        case 267: Far<267>.mark(storage, to: bits)
        case 269: Far<269>.mark(storage, to: bits)
        case 271: Far<271>.mark(storage, to: bits)
        case 273: Far<273>.mark(storage, to: bits)
        case 275: Far<275>.mark(storage, to: bits)
        case 277: Far<277>.mark(storage, to: bits)
        case 279: Far<279>.mark(storage, to: bits)
        case 281: Far<281>.mark(storage, to: bits)
        case 283: Far<283>.mark(storage, to: bits)
        case 285: Far<285>.mark(storage, to: bits)
        case 287: Far<287>.mark(storage, to: bits)
        case 289: Far<289>.mark(storage, to: bits)
        case 291: Far<291>.mark(storage, to: bits)
        case 293: Far<293>.mark(storage, to: bits)
        case 295: Far<295>.mark(storage, to: bits)
        case 297: Far<297>.mark(storage, to: bits)
        case 299: Far<299>.mark(storage, to: bits)
        case 301: Far<301>.mark(storage, to: bits)
        case 303: Far<303>.mark(storage, to: bits)
        case 305: Far<305>.mark(storage, to: bits)
        case 307: Far<307>.mark(storage, to: bits)
        case 309: Far<309>.mark(storage, to: bits)
        case 311: Far<311>.mark(storage, to: bits)
        case 313: Far<313>.mark(storage, to: bits)
        case 315: Far<315>.mark(storage, to: bits)
        case 317: Far<317>.mark(storage, to: bits)
        case 319: Far<319>.mark(storage, to: bits)
        case 321: Far<321>.mark(storage, to: bits)
        case 323: Far<323>.mark(storage, to: bits)
        case 325: Far<325>.mark(storage, to: bits)
        case 327: Far<327>.mark(storage, to: bits)
        case 329: Far<329>.mark(storage, to: bits)
        case 331: Far<331>.mark(storage, to: bits)
        case 333: Far<333>.mark(storage, to: bits)
        case 335: Far<335>.mark(storage, to: bits)
        case 337: Far<337>.mark(storage, to: bits)
        case 339: Far<339>.mark(storage, to: bits)
        case 341: Far<341>.mark(storage, to: bits)
        case 343: Far<343>.mark(storage, to: bits)
        case 345: Far<345>.mark(storage, to: bits)
        case 347: Far<347>.mark(storage, to: bits)
        case 349: Far<349>.mark(storage, to: bits)
        case 351: Far<351>.mark(storage, to: bits)
        case 353: Far<353>.mark(storage, to: bits)
        case 355: Far<355>.mark(storage, to: bits)
        case 357: Far<357>.mark(storage, to: bits)
        case 359: Far<359>.mark(storage, to: bits)
        case 361: Far<361>.mark(storage, to: bits)
        case 363: Far<363>.mark(storage, to: bits)
        case 365: Far<365>.mark(storage, to: bits)
        case 367: Far<367>.mark(storage, to: bits)
        case 369: Far<369>.mark(storage, to: bits)
        case 371: Far<371>.mark(storage, to: bits)
        case 373: Far<373>.mark(storage, to: bits)
        case 375: Far<375>.mark(storage, to: bits)
        case 377: Far<377>.mark(storage, to: bits)
        case 379: Far<379>.mark(storage, to: bits)
        case 381: Far<381>.mark(storage, to: bits)
        case 383: Far<383>.mark(storage, to: bits)
        case 385: Far<385>.mark(storage, to: bits)
        case 387: Far<387>.mark(storage, to: bits)
        case 389: Far<389>.mark(storage, to: bits)
        case 391: Far<391>.mark(storage, to: bits)
        case 393: Far<393>.mark(storage, to: bits)
        case 395: Far<395>.mark(storage, to: bits)
        case 397: Far<397>.mark(storage, to: bits)
        case 399: Far<399>.mark(storage, to: bits)
        case 401: Far<401>.mark(storage, to: bits)
        case 403: Far<403>.mark(storage, to: bits)
        case 405: Far<405>.mark(storage, to: bits)
        case 407: Far<407>.mark(storage, to: bits)
        case 409: Far<409>.mark(storage, to: bits)
        case 411: Far<411>.mark(storage, to: bits)
        case 413: Far<413>.mark(storage, to: bits)
        case 415: Far<415>.mark(storage, to: bits)
        case 417: Far<417>.mark(storage, to: bits)
        case 419: Far<419>.mark(storage, to: bits)
        case 421: Far<421>.mark(storage, to: bits)
        case 423: Far<423>.mark(storage, to: bits)
        case 425: Far<425>.mark(storage, to: bits)
        case 427: Far<427>.mark(storage, to: bits)
        case 429: Far<429>.mark(storage, to: bits)
        case 431: Far<431>.mark(storage, to: bits)
        case 433: Far<433>.mark(storage, to: bits)
        case 435: Far<435>.mark(storage, to: bits)
        case 437: Far<437>.mark(storage, to: bits)
        case 439: Far<439>.mark(storage, to: bits)
        case 441: Far<441>.mark(storage, to: bits)
        case 443: Far<443>.mark(storage, to: bits)
        case 445: Far<445>.mark(storage, to: bits)
        case 447: Far<447>.mark(storage, to: bits)
        case 449: Far<449>.mark(storage, to: bits)
        case 451: Far<451>.mark(storage, to: bits)
        case 453: Far<453>.mark(storage, to: bits)
        case 455: Far<455>.mark(storage, to: bits)
        case 457: Far<457>.mark(storage, to: bits)
        case 459: Far<459>.mark(storage, to: bits)
        case 461: Far<461>.mark(storage, to: bits)
        case 463: Far<463>.mark(storage, to: bits)
        case 465: Far<465>.mark(storage, to: bits)
        case 467: Far<467>.mark(storage, to: bits)
        case 469: Far<469>.mark(storage, to: bits)
        case 471: Far<471>.mark(storage, to: bits)
        case 473: Far<473>.mark(storage, to: bits)
        case 475: Far<475>.mark(storage, to: bits)
        case 477: Far<477>.mark(storage, to: bits)
        case 479: Far<479>.mark(storage, to: bits)
        case 481: Far<481>.mark(storage, to: bits)
        case 483: Far<483>.mark(storage, to: bits)
        case 485: Far<485>.mark(storage, to: bits)
        case 487: Far<487>.mark(storage, to: bits)
        case 489: Far<489>.mark(storage, to: bits)
        case 491: Far<491>.mark(storage, to: bits)
        case 493: Far<493>.mark(storage, to: bits)
        case 495: Far<495>.mark(storage, to: bits)
        case 497: Far<497>.mark(storage, to: bits)
        case 499: Far<499>.mark(storage, to: bits)
        case 501: Far<501>.mark(storage, to: bits)
        case 503: Far<503>.mark(storage, to: bits)
        case 505: Far<505>.mark(storage, to: bits)
        case 507: Far<507>.mark(storage, to: bits)
        case 509: Far<509>.mark(storage, to: bits)
        case 511: Far<511>.mark(storage, to: bits)
        case 513: Far<513>.mark(storage, to: bits)
        case 515: Far<515>.mark(storage, to: bits)
        case 517: Far<517>.mark(storage, to: bits)
        case 519: Far<519>.mark(storage, to: bits)
        case 521: Far<521>.mark(storage, to: bits)
        case 523: Far<523>.mark(storage, to: bits)
        case 525: Far<525>.mark(storage, to: bits)
        case 527: Far<527>.mark(storage, to: bits)
        case 529: Far<529>.mark(storage, to: bits)
        case 531: Far<531>.mark(storage, to: bits)
        case 533: Far<533>.mark(storage, to: bits)
        case 535: Far<535>.mark(storage, to: bits)
        case 537: Far<537>.mark(storage, to: bits)
        case 539: Far<539>.mark(storage, to: bits)
        case 541: Far<541>.mark(storage, to: bits)
        case 543: Far<543>.mark(storage, to: bits)
        case 545: Far<545>.mark(storage, to: bits)
        case 547: Far<547>.mark(storage, to: bits)
        case 549: Far<549>.mark(storage, to: bits)
        case 551: Far<551>.mark(storage, to: bits)
        case 553: Far<553>.mark(storage, to: bits)
        case 555: Far<555>.mark(storage, to: bits)
        case 557: Far<557>.mark(storage, to: bits)
        case 559: Far<559>.mark(storage, to: bits)
        case 561: Far<561>.mark(storage, to: bits)
        case 563: Far<563>.mark(storage, to: bits)
        case 565: Far<565>.mark(storage, to: bits)
        case 567: Far<567>.mark(storage, to: bits)
        case 569: Far<569>.mark(storage, to: bits)
        case 571: Far<571>.mark(storage, to: bits)
        case 573: Far<573>.mark(storage, to: bits)
        case 575: Far<575>.mark(storage, to: bits)
        case 577: Far<577>.mark(storage, to: bits)
        case 579: Far<579>.mark(storage, to: bits)
        case 581: Far<581>.mark(storage, to: bits)
        case 583: Far<583>.mark(storage, to: bits)
        case 585: Far<585>.mark(storage, to: bits)
        case 587: Far<587>.mark(storage, to: bits)
        case 589: Far<589>.mark(storage, to: bits)
        case 591: Far<591>.mark(storage, to: bits)
        case 593: Far<593>.mark(storage, to: bits)
        case 595: Far<595>.mark(storage, to: bits)
        case 597: Far<597>.mark(storage, to: bits)
        case 599: Far<599>.mark(storage, to: bits)
        case 601: Far<601>.mark(storage, to: bits)
        case 603: Far<603>.mark(storage, to: bits)
        case 605: Far<605>.mark(storage, to: bits)
        case 607: Far<607>.mark(storage, to: bits)
        case 609: Far<609>.mark(storage, to: bits)
        case 611: Far<611>.mark(storage, to: bits)
        case 613: Far<613>.mark(storage, to: bits)
        case 615: Far<615>.mark(storage, to: bits)
        case 617: Far<617>.mark(storage, to: bits)
        case 619: Far<619>.mark(storage, to: bits)
        case 621: Far<621>.mark(storage, to: bits)
        case 623: Far<623>.mark(storage, to: bits)
        case 625: Far<625>.mark(storage, to: bits)
        case 627: Far<627>.mark(storage, to: bits)
        case 629: Far<629>.mark(storage, to: bits)
        case 631: Far<631>.mark(storage, to: bits)
        case 633: Far<633>.mark(storage, to: bits)
        case 635: Far<635>.mark(storage, to: bits)
        case 637: Far<637>.mark(storage, to: bits)
        case 639: Far<639>.mark(storage, to: bits)
        case 641: Far<641>.mark(storage, to: bits)
        case 643: Far<643>.mark(storage, to: bits)
        case 645: Far<645>.mark(storage, to: bits)
        case 647: Far<647>.mark(storage, to: bits)
        case 649: Far<649>.mark(storage, to: bits)
        case 651: Far<651>.mark(storage, to: bits)
        case 653: Far<653>.mark(storage, to: bits)
        case 655: Far<655>.mark(storage, to: bits)
        case 657: Far<657>.mark(storage, to: bits)
        case 659: Far<659>.mark(storage, to: bits)
        case 661: Far<661>.mark(storage, to: bits)
        case 663: Far<663>.mark(storage, to: bits)
        case 665: Far<665>.mark(storage, to: bits)
        case 667: Far<667>.mark(storage, to: bits)
        case 669: Far<669>.mark(storage, to: bits)
        case 671: Far<671>.mark(storage, to: bits)
        case 673: Far<673>.mark(storage, to: bits)
        case 675: Far<675>.mark(storage, to: bits)
        case 677: Far<677>.mark(storage, to: bits)
        case 679: Far<679>.mark(storage, to: bits)
        case 681: Far<681>.mark(storage, to: bits)
        case 683: Far<683>.mark(storage, to: bits)
        case 685: Far<685>.mark(storage, to: bits)
        case 687: Far<687>.mark(storage, to: bits)
        case 689: Far<689>.mark(storage, to: bits)
        case 691: Far<691>.mark(storage, to: bits)
        case 693: Far<693>.mark(storage, to: bits)
        case 695: Far<695>.mark(storage, to: bits)
        case 697: Far<697>.mark(storage, to: bits)
        case 699: Far<699>.mark(storage, to: bits)
        case 701: Far<701>.mark(storage, to: bits)
        case 703: Far<703>.mark(storage, to: bits)
        case 705: Far<705>.mark(storage, to: bits)
        case 707: Far<707>.mark(storage, to: bits)
        case 709: Far<709>.mark(storage, to: bits)
        case 711: Far<711>.mark(storage, to: bits)
        case 713: Far<713>.mark(storage, to: bits)
        case 715: Far<715>.mark(storage, to: bits)
        case 717: Far<717>.mark(storage, to: bits)
        case 719: Far<719>.mark(storage, to: bits)
        case 721: Far<721>.mark(storage, to: bits)
        case 723: Far<723>.mark(storage, to: bits)
        case 725: Far<725>.mark(storage, to: bits)
        case 727: Far<727>.mark(storage, to: bits)
        case 729: Far<729>.mark(storage, to: bits)
        case 731: Far<731>.mark(storage, to: bits)
        case 733: Far<733>.mark(storage, to: bits)
        case 735: Far<735>.mark(storage, to: bits)
        case 737: Far<737>.mark(storage, to: bits)
        case 739: Far<739>.mark(storage, to: bits)
        case 741: Far<741>.mark(storage, to: bits)
        case 743: Far<743>.mark(storage, to: bits)
        case 745: Far<745>.mark(storage, to: bits)
        case 747: Far<747>.mark(storage, to: bits)
        case 749: Far<749>.mark(storage, to: bits)
        case 751: Far<751>.mark(storage, to: bits)
        case 753: Far<753>.mark(storage, to: bits)
        case 755: Far<755>.mark(storage, to: bits)
        case 757: Far<757>.mark(storage, to: bits)
        case 759: Far<759>.mark(storage, to: bits)
        case 761: Far<761>.mark(storage, to: bits)
        case 763: Far<763>.mark(storage, to: bits)
        case 765: Far<765>.mark(storage, to: bits)
        case 767: Far<767>.mark(storage, to: bits)
        case 769: Far<769>.mark(storage, to: bits)
        case 771: Far<771>.mark(storage, to: bits)
        case 773: Far<773>.mark(storage, to: bits)
        case 775: Far<775>.mark(storage, to: bits)
        case 777: Far<777>.mark(storage, to: bits)
        case 779: Far<779>.mark(storage, to: bits)
        case 781: Far<781>.mark(storage, to: bits)
        case 783: Far<783>.mark(storage, to: bits)
        case 785: Far<785>.mark(storage, to: bits)
        case 787: Far<787>.mark(storage, to: bits)
        case 789: Far<789>.mark(storage, to: bits)
        case 791: Far<791>.mark(storage, to: bits)
        case 793: Far<793>.mark(storage, to: bits)
        case 795: Far<795>.mark(storage, to: bits)
        case 797: Far<797>.mark(storage, to: bits)
        case 799: Far<799>.mark(storage, to: bits)
        case 801: Far<801>.mark(storage, to: bits)
        case 803: Far<803>.mark(storage, to: bits)
        case 805: Far<805>.mark(storage, to: bits)
        case 807: Far<807>.mark(storage, to: bits)
        case 809: Far<809>.mark(storage, to: bits)
        case 811: Far<811>.mark(storage, to: bits)
        case 813: Far<813>.mark(storage, to: bits)
        case 815: Far<815>.mark(storage, to: bits)
        case 817: Far<817>.mark(storage, to: bits)
        case 819: Far<819>.mark(storage, to: bits)
        case 821: Far<821>.mark(storage, to: bits)
        case 823: Far<823>.mark(storage, to: bits)
        case 825: Far<825>.mark(storage, to: bits)
        case 827: Far<827>.mark(storage, to: bits)
        case 829: Far<829>.mark(storage, to: bits)
        case 831: Far<831>.mark(storage, to: bits)
        case 833: Far<833>.mark(storage, to: bits)
        case 835: Far<835>.mark(storage, to: bits)
        case 837: Far<837>.mark(storage, to: bits)
        case 839: Far<839>.mark(storage, to: bits)
        case 841: Far<841>.mark(storage, to: bits)
        case 843: Far<843>.mark(storage, to: bits)
        case 845: Far<845>.mark(storage, to: bits)
        case 847: Far<847>.mark(storage, to: bits)
        case 849: Far<849>.mark(storage, to: bits)
        case 851: Far<851>.mark(storage, to: bits)
        case 853: Far<853>.mark(storage, to: bits)
        case 855: Far<855>.mark(storage, to: bits)
        case 857: Far<857>.mark(storage, to: bits)
        case 859: Far<859>.mark(storage, to: bits)
        case 861: Far<861>.mark(storage, to: bits)
        case 863: Far<863>.mark(storage, to: bits)
        case 865: Far<865>.mark(storage, to: bits)
        case 867: Far<867>.mark(storage, to: bits)
        case 869: Far<869>.mark(storage, to: bits)
        case 871: Far<871>.mark(storage, to: bits)
        case 873: Far<873>.mark(storage, to: bits)
        case 875: Far<875>.mark(storage, to: bits)
        case 877: Far<877>.mark(storage, to: bits)
        case 879: Far<879>.mark(storage, to: bits)
        case 881: Far<881>.mark(storage, to: bits)
        case 883: Far<883>.mark(storage, to: bits)
        case 885: Far<885>.mark(storage, to: bits)
        case 887: Far<887>.mark(storage, to: bits)
        case 889: Far<889>.mark(storage, to: bits)
        case 891: Far<891>.mark(storage, to: bits)
        case 893: Far<893>.mark(storage, to: bits)
        case 895: Far<895>.mark(storage, to: bits)
        case 897: Far<897>.mark(storage, to: bits)
        case 899: Far<899>.mark(storage, to: bits)
        case 901: Far<901>.mark(storage, to: bits)
        case 903: Far<903>.mark(storage, to: bits)
        case 905: Far<905>.mark(storage, to: bits)
        case 907: Far<907>.mark(storage, to: bits)
        case 909: Far<909>.mark(storage, to: bits)
        case 911: Far<911>.mark(storage, to: bits)
        case 913: Far<913>.mark(storage, to: bits)
        case 915: Far<915>.mark(storage, to: bits)
        case 917: Far<917>.mark(storage, to: bits)
        case 919: Far<919>.mark(storage, to: bits)
        case 921: Far<921>.mark(storage, to: bits)
        case 923: Far<923>.mark(storage, to: bits)
        case 925: Far<925>.mark(storage, to: bits)
        case 927: Far<927>.mark(storage, to: bits)
        case 929: Far<929>.mark(storage, to: bits)
        case 931: Far<931>.mark(storage, to: bits)
        case 933: Far<933>.mark(storage, to: bits)
        case 935: Far<935>.mark(storage, to: bits)
        case 937: Far<937>.mark(storage, to: bits)
        case 939: Far<939>.mark(storage, to: bits)
        case 941: Far<941>.mark(storage, to: bits)
        case 943: Far<943>.mark(storage, to: bits)
        case 945: Far<945>.mark(storage, to: bits)
        case 947: Far<947>.mark(storage, to: bits)
        case 949: Far<949>.mark(storage, to: bits)
        case 951: Far<951>.mark(storage, to: bits)
        case 953: Far<953>.mark(storage, to: bits)
        case 955: Far<955>.mark(storage, to: bits)
        case 957: Far<957>.mark(storage, to: bits)
        case 959: Far<959>.mark(storage, to: bits)
        case 961: Far<961>.mark(storage, to: bits)
        case 963: Far<963>.mark(storage, to: bits)
        case 965: Far<965>.mark(storage, to: bits)
        case 967: Far<967>.mark(storage, to: bits)
        case 969: Far<969>.mark(storage, to: bits)
        case 971: Far<971>.mark(storage, to: bits)
        case 973: Far<973>.mark(storage, to: bits)
        case 975: Far<975>.mark(storage, to: bits)
        case 977: Far<977>.mark(storage, to: bits)
        case 979: Far<979>.mark(storage, to: bits)
        case 981: Far<981>.mark(storage, to: bits)
        case 983: Far<983>.mark(storage, to: bits)
        case 985: Far<985>.mark(storage, to: bits)
        case 987: Far<987>.mark(storage, to: bits)
        case 989: Far<989>.mark(storage, to: bits)
        case 991: Far<991>.mark(storage, to: bits)
        case 993: Far<993>.mark(storage, to: bits)
        case 995: Far<995>.mark(storage, to: bits)
        case 997: Far<997>.mark(storage, to: bits)
        default: markSparseMultiples(of: p, from: square)
        }
    }

    // The marking code for one odd factor. Swift compiles a separate copy for each `p`,
    // in which everything that follows from `p` alone is a constant. The types differ in
    // how they mark, and use what measured fastest. Package.swift defines CHUNKS_512 and
    // CHUNKS_TO_255 for the processors that gain from them.

    /// Factors 3 to 29.
    private enum Small<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            sweep(storage, of: p, to: end, by: Lanes.self, most: 32, marks: 0)
        }
    }

    /// Factors 31 to 63. Plain words suit arm64 better. On x86-64 the compiler would turn
    /// a loop over them into gathers and scatters, which some processors run slowly.
    private enum Middle<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            #if arch(arm64)
            sweep(storage, of: p, to: end, by: Word.self, most: 64, marks: 0)
            #else
            sweep(storage, of: p, to: end, by: Lanes.self, most: 64, marks: 0)
            #endif
        }
    }

    /// Factors 65 to 127.
    private enum Large<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            #if arch(arm64)
            markSpaced(storage, of: p, to: end)
            #else
            sweep(storage, of: p, to: end, by: Whole.self, most: 128, marks: 8)
            #endif
        }
    }

    /// Factors 129 to 179.
    private enum Wide<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            #if arch(x86_64) && (CHUNKS_512 || CHUNKS_TO_255)
            sweep(storage, of: p, to: end, by: Whole.self, most: 192, marks: 4)
            #else
            markSpaced(storage, of: p, to: end)
            #endif
        }
    }

    /// Factors 181 to 255.
    private enum Wider<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            #if arch(x86_64) && CHUNKS_TO_255
            sweep(storage, of: p, to: end, by: Whole.self, most: 256, marks: 4)
            #else
            markSpaced(storage, of: p, to: end)
            #endif
        }
    }

    /// Factors 257 to 997. Larger ones, which only a limit above a million needs, take the
    /// same steps with positions worked out at run time.
    private enum Far<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            markSpaced(storage, of: p, to: end)
        }
    }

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

/// Marks every multiple of p from p² up to bit `end`, in ascending order, one chunk at a
/// time. Each chunk is loaded and stored once.
@inline(always)
private func sweep<C: Chunk>(
    _ storage: UnsafeMutablePointer<UInt8>, of p: Int, to end: Int, by chunk: C.Type, most: Int, marks: Int
) {
    let bytes = UnsafeMutableRawPointer(storage)
    let square = (p * p - 3) / 2
    let first = square / C.width + 1
    guard first * C.width <= end else {
        markSingles(storage, of: p, from: square, to: end)
        return
    }
    // The chunk that holds p², from p² on.
    C.mark(bytes, first - 1, from: square, of: p, marks: marks)

    // After it the positions repeat every p chunks.
    let start = p - 1 - (first * C.width - square - 1) % p
    let groups = (end / C.width - first) / p
    var group = bytes + first * (C.width / 8)
    for _ in 0..<groups {
        writeOut(p, most: most) { C.mark(group, $0, from: start, of: p, marks: marks) }
        group += C.width / 8 * p
    }
    // Fewer than p whole chunks remain, plus any partial one.
    let chunks = (end / C.width - first) % p
    writeOut(p, most: most) { if $0 < chunks { C.mark(group, $0, from: start, of: p, marks: marks) } }
    let past = chunks * C.width > start ? (chunks * C.width - start + p - 1) / p : 0
    markSingles(storage, of: p, from: (first + groups * p) * C.width + start + past * p, to: end)
}

/// A way to mark one chunk of `width` bits: each multiple of p in it, one after the other.
/// The multiples are counted from bit `start`. Words are little-endian, so bit i is bit
/// i & 7 of byte i >> 3.
private protocol Chunk {
    static var width: Int { get }
    /// `marks` is at least the number of multiples in a chunk, where the chunk asks for it.
    static func mark(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int, marks: Int)
}

/// Four 64-bit lanes, for factors below 64, which mark every lane.
private enum Lanes: Chunk {
    @inline(always)
    static var width: Int { 256 }

    @inline(always)
    static func mark(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int, marks: Int) {
        var chunk = base.loadUnaligned(fromByteOffset: index &* 32, as: SIMD4<UInt64>.self)
        chunk[0] = marked(chunk[0], word: index &* 4, from: start, of: p)
        chunk[1] = marked(chunk[1], word: index &* 4 &+ 1, from: start, of: p)
        chunk[2] = marked(chunk[2], word: index &* 4 &+ 2, from: start, of: p)
        chunk[3] = marked(chunk[3], word: index &* 4 &+ 3, from: start, of: p)
        base.storeBytes(of: chunk, toByteOffset: index &* 32, as: SIMD4<UInt64>.self)
    }
}

#if arch(arm64)
/// One 64-bit word.
private enum Word: Chunk {
    @inline(always)
    static var width: Int { 64 }

    @inline(always)
    static func mark(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int, marks: Int) {
        let word = base.loadUnaligned(fromByteOffset: index &* 8, as: UInt64.self)
        base.storeBytes(of: marked(word, word: index, from: start, of: p), toByteOffset: index &* 8, as: UInt64.self)
    }
}

/// Marks every multiple of p, above 64, from p² up to bit `end`, in ascending order, each
/// in a 64-bit word of its own. A group is 64 multiples in p words.
@inline(always)
private func markSpaced(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, to end: Int) {
    @inline(always)
    func markWord(_ group: UnsafeMutableRawPointer, _ bit: Int) {
        let value = UInt64(littleEndian: group.loadUnaligned(fromByteOffset: bit &>> 6 &* 8, as: UInt64.self))
        let marked = value | 1 &<< (bit & 63)
        group.storeBytes(of: marked.littleEndian, toByteOffset: bit &>> 6 &* 8, as: UInt64.self)
    }
    let square = (p * p - 3) / 2
    let words = end / 64 * 64
    let marks = square < words ? (words - 1 - square) / p + 1 : 0
    var group = UnsafeMutableRawPointer(storage) + square / 64 * 8
    for _ in 0..<marks / 64 {
        writeOut(64, most: 64) { markWord(group, square & 63 &+ $0 &* p) }
        group += 8 * p
    }
    let rest = marks % 64
    writeOut(64, most: 64) { if $0 < rest { markWord(group, square & 63 &+ $0 &* p) } }
    markSingles(storage, of: p, from: square + marks * p, to: end)
}
#else
/// A whole vector, for factors above 64, which leave some lanes without a multiple. Each
/// mark is one OR of the whole chunk, so the compiler keeps the chunk in one piece.
private enum Whole: Chunk {
    #if CHUNKS_512
    typealias Vector = SIMD8<UInt64>
    #else
    typealias Vector = SIMD4<UInt64>
    #endif

    @inline(always)
    static var width: Int { MemoryLayout<Vector>.size * 8 }

    @inline(always)
    static func mark(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int, marks: Int) {
        var chunk = base.loadUnaligned(fromByteOffset: index &* (width / 8), as: Vector.self)
        let bit = firstBit(from: index &* width, start: start, of: p)
        mark(&chunk, bit); mark(&chunk, bit &+ p); mark(&chunk, bit &+ 2 &* p); mark(&chunk, bit &+ 3 &* p)
        #if CHUNKS_512
        if marks > 4 {
            mark(&chunk, bit &+ 4 &* p); mark(&chunk, bit &+ 5 &* p)
            mark(&chunk, bit &+ 6 &* p); mark(&chunk, bit &+ 7 &* p)
        }
        #endif
        base.storeBytes(of: chunk, toByteOffset: index &* (width / 8), as: Vector.self)
    }

    /// Marks one bit, if it is in the chunk.
    @inline(always)
    static func mark(_ chunk: inout Vector, _ bit: Int) {
        guard bit < width else { return }
        var mark = Vector(repeating: 0)
        mark[bit >> 6] = (UInt64(1) &<< (bit & 63)).littleEndian
        #if CHUNKS_512
        let marked = Builtin.or_Vec8xInt64(chunk._storage._value, mark._storage._value)
        #else
        let marked = Builtin.or_Vec4xInt64(chunk._storage._value, mark._storage._value)
        #endif
        chunk = unsafeBitCast(marked, to: Vector.self)
    }
}

/// Marks every multiple of p, above 64, from p² up to bit `end`, in ascending order, each
/// in a byte of its own. A group is eight multiples in p bytes.
@inline(always)
private func markSpaced(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, to end: Int) {
    @inline(always)
    func markByte(_ group: UnsafeMutablePointer<UInt8>, _ bit: Int) {
        group[bit &>> 3] |= 1 &<< (bit & 7)
    }
    let square = (p * p - 3) / 2
    let bit = square % 8
    let marks = square < end ? (end - 1 - square) / p + 1 : 0
    var group = storage + square / 8
    for _ in 0..<marks / 8 {
        markByte(group, bit); markByte(group, bit + p); markByte(group, bit + 2 * p); markByte(group, bit + 3 * p)
        markByte(group, bit + 4 * p); markByte(group, bit + 5 * p); markByte(group, bit + 6 * p); markByte(group, bit + 7 * p)
        group += p
    }
    let rest = marks % 8
    if rest > 0 { markByte(group, bit) }
    if rest > 1 { markByte(group, bit + p) }
    if rest > 2 { markByte(group, bit + 2 * p) }
    if rest > 3 { markByte(group, bit + 3 * p) }
    if rest > 4 { markByte(group, bit + 4 * p) }
    if rest > 5 { markByte(group, bit + 5 * p) }
    if rest > 6 { markByte(group, bit + 6 * p) }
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
/// work out every position at run time. `most` is 32, 64, 128, 192 or 256, at least `count`.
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
    if most > 128 { eight(128); eight(136); eight(144); eight(152); eight(160); eight(168); eight(176); eight(184) }
    if most > 192 { eight(192); eight(200); eight(208); eight(216); eight(224); eight(232); eight(240); eight(248) }
}
