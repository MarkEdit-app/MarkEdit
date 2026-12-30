import { WebModule } from '../webModule';
import {
  SearchOperation,
  SearchOptions,
  SearchCounterInfo,
  setState,
  updateQuery,
  updateHasSelection,
  selectAllOccurrences,
  selectNextOccurrence,
  findNext,
  findPrevious,
  replaceNext,
  replaceAll,
  searchCounterInfo,
  hasVisibleSelectedMatch,
  performOperation,
} from '../../modules/search';

export interface SearchNavigationResult {
  hadSelectedMatch: boolean;
  counter: SearchCounterInfo;
}

/**
 * @shouldExport true
 * @invokePath search
 * @overrideModuleName WebBridgeSearch
 */
export interface WebModuleSearch extends WebModule {
  setState({ enabled }: { enabled: boolean }): void;
  updateQuery({ options }: { options: SearchOptions }): SearchCounterInfo;
  updateHasSelection(): void;
  performOperation({ operation }: { operation: SearchOperation }): void;
  findNext({ search }: { search: string }): SearchNavigationResult;
  findPrevious({ search }: { search: string }): SearchNavigationResult;
  replaceNext(): void;
  replaceAll(): void;
  selectAllOccurrences(): void;
  selectNextOccurrence(): boolean;
  getCounterInfo(): SearchCounterInfo;
}

export class WebModuleSearchImpl implements WebModuleSearch {
  setState({ enabled }: { enabled: boolean }): void {
    setState(enabled);
  }

  updateQuery({ options }: { options: SearchOptions }): SearchCounterInfo {
    updateQuery(options);
    return searchCounterInfo();
  }

  updateHasSelection(): void {
    updateHasSelection();
  }

  performOperation({ operation }: { operation: SearchOperation }): void {
    performOperation(operation);
  }

  findNext({ search }: { search: string }): SearchNavigationResult {
    const hadSelectedMatch = hasVisibleSelectedMatch();
    findNext(search);
    return { hadSelectedMatch, counter: searchCounterInfo() };
  }

  findPrevious({ search }: { search: string }): SearchNavigationResult {
    const hadSelectedMatch = hasVisibleSelectedMatch();
    findPrevious(search);
    return { hadSelectedMatch, counter: searchCounterInfo() };
  }

  replaceNext(): void {
    replaceNext();
  }

  replaceAll(): void {
    replaceAll();
  }

  selectAllOccurrences(): void {
    selectAllOccurrences();
  }

  selectNextOccurrence(): boolean {
    return selectNextOccurrence();
  }

  getCounterInfo(): SearchCounterInfo {
    return searchCounterInfo();
  }
}
