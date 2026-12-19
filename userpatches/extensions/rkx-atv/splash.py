"""Short-lived Weston kiosk client while Waydroid boots."""
import math
import time

PERIOD = 3.2
FONT = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'


def brightness(elapsed):
    return round(185 - 70 * math.cos(math.tau * elapsed / PERIOD))


def make_title(pygame, screen):
    width, height = screen.get_size()
    size = max(1, round(min(width / 18, height / 10)))
    font = pygame.font.Font(FONT, size)
    title = font.render('Android TV', True, 'white').convert_alpha()
    # Center visible glyphs, excluding the font's ascent/descent padding.
    title = title.subsurface(title.get_bounding_rect()).copy()
    return title, title.get_rect(center=screen.get_rect().center)


def main():
    import pygame
    # No mixer or joystick initialization during HDMI audio and remote setup.
    pygame.display.init()
    pygame.font.init()
    try:
        screen = pygame.display.set_mode((0, 0), pygame.FULLSCREEN | pygame.NOFRAME)
        pygame.mouse.set_visible(False)
        title, rect = make_title(pygame, screen)
        screen.fill('black')
        clock = pygame.time.Clock()
        start = time.monotonic()
        while True:
            if any(event.type == pygame.QUIT for event in pygame.event.get()):
                return
            title.set_alpha(brightness(time.monotonic() - start))
            screen.fill('black', rect)
            screen.blit(title, rect)
            pygame.display.flip()
            clock.tick(30)
    finally:
        pygame.quit()


if __name__ == '__main__':
    main()
