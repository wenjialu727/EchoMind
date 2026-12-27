"""Self-authored, non-user test inputs. No network operations."""
CASES = [
    ("bank", "Maya deposited her first paycheck at the bank.", "bank.finance"),
    ("bank", "A heron stood on the muddy river bank.", "bank.shore"),
    ("take off", "The cargo plane will take off before sunrise.", "take-off.flight"),
    ("take off", "Please take off your wet boots before coming inside.", "take-off.remove"),
    ("address", "Our engineers must address the delay today.", "address.solve"),
    ("bank", "The pilot had to bank sharply to the left.", "suggested"),
    ("bank", "I saw it near the bank.", "uncertain"),
    ("lantern", "Nora hung a paper lantern above the door.", "dict.1.lantern.lantern.0"),
    ("", "Although it was raining, we kept walking along the river.", "translated"),
    ("", "By the time the train arrived, I had already finished my book.", "translated"),
]


def request(index):
    term, sentence, _ = CASES[index]
    if not term:
        return dict(mode="translate", sentence=sentence)
    return dict(mode="sense", term=term, start=sentence.index(term), sentence=sentence)
