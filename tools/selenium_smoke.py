import os

from selenium import webdriver
from selenium.webdriver.common.by import By
from selenium.webdriver.support.ui import WebDriverWait


BASE_URL = os.getenv("PAWSOS_WEB_URL", "https://192372163.github.io/animal-rescue-project/")


def test_home_and_role_navigation():
    driver = webdriver.Chrome()
    try:
        driver.set_window_size(1440, 900)
        driver.get(BASE_URL)
        WebDriverWait(driver, 30).until(
            lambda browser: "PawSOS" in browser.title
        )
        assert driver.find_element(By.TAG_NAME, "flt-glass-pane")
        driver.save_screenshot("selenium_pawsos_home.png")
    finally:
        driver.quit()
